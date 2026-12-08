// Sends the push notifications of a new notification or message.
//
// Called by the database right after the insert commits (migration
// create_push_sending), with the project's secret key, never by the app.
// The database chooses who is told and what about (push_for_notification,
// push_for_message); this function only writes the texts (texts.ts) and
// sends them through FCM (fcm.ts). Without the FIREBASE_SERVICE_ACCOUNT
// secret, it sends nothing.

import "@supabase/functions-js/edge-runtime.d.ts";
import { withSupabase } from "@supabase/server";
import { parseServiceAccount, type Push, sendAll } from "./fcm.ts";
import {
  type MessageRow,
  messagePush,
  type NotificationRow,
  notificationPush,
} from "./texts.ts";

export default {
  fetch: withSupabase(
    { auth: "secret", errors: { detailed: false } },
    async (req, ctx) => {
      if (req.method !== "POST") {
        return Response.json({ error: "method_not_allowed" }, { status: 405 });
      }
      const request = await req.json().catch(() => null) as {
        notification_id?: unknown;
        message_id?: unknown;
      } | null;
      const notificationId = request?.notification_id;
      const messageId = request?.message_id;
      if (typeof notificationId !== "string" && typeof messageId !== "string") {
        return Response.json({ error: "bad_request" }, { status: 400 });
      }

      // Checked first: choosing a message's recipients starts their
      // cooldown, which must not happen for a push never sent.
      const account = parseServiceAccount(
        Deno.env.get("FIREBASE_SERVICE_ACCOUNT") ?? "",
      );
      if (account === null) {
        console.warn("send-push skipped: FIREBASE_SERVICE_ACCOUNT missing");
        return Response.json({ skipped: true });
      }

      const admin = ctx.supabaseAdmin;
      try {
        let pushes: Push[];
        if (typeof notificationId === "string") {
          const { data, error } = await admin.rpc("push_for_notification", {
            notification_id: notificationId,
          });
          if (error) throw error;
          pushes = (data as NotificationRow[])
            .map((row) => notificationPush(row, notificationId))
            .filter((push): push is Push => push !== null);
        } else {
          const { data, error } = await admin.rpc("push_for_message", {
            message_id: messageId,
          });
          if (error) throw error;
          pushes = (data as MessageRow[]).map(messagePush);
        }

        const { sent, stale } = await sendAll(account, pushes);
        if (stale.length > 0) {
          const { error } = await admin.rpc("forget_push_tokens", {
            tokens: stale,
          });
          if (error) console.error("stale tokens kept", { error });
        }
        return Response.json({ sent, forgotten: stale.length });
      } catch (error) {
        console.error("send-push failed", { error });
        return Response.json({ error: "send_failed" }, { status: 500 });
      }
    },
  ),
};
