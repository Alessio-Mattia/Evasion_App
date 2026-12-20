// Run by the CI (functions-tests), or: deno test supabase/functions/send-push

import { assertEquals } from "jsr:@std/assert@1";
import { fcmMessage, parseServiceAccount } from "./fcm.ts";
import { messagePush, notificationPush, shorten } from "./texts.ts";

const notification = {
  token: "t1",
  platform: "ios",
  kind: "match",
  other_user_id: "user-2",
  other_name: "Léa",
  group_id: null,
  group_title: null,
};

Deno.test("a match names the other person", () => {
  const push = notificationPush(notification, "n1")!;
  assertEquals(push.title, "Nouveau match");
  assertEquals(push.body, "Léa et toi, c'est réciproque. Écris-lui !");
  assertEquals(push.data, {
    type: "match",
    notification_id: "n1",
    other_user_id: "user-2",
  });
});

Deno.test("someone not named stays unnamed, even in the data", () => {
  const push = notificationPush({
    ...notification,
    kind: "event_request",
    other_name: null,
    group_id: "g1",
    group_title: "Dîner",
  }, "n1")!;
  assertEquals(push.title, "Dîner");
  assertEquals(push.body, "Quelqu'un demande à rejoindre ton événement.");
  assertEquals(push.data.other_user_id, undefined);
});

Deno.test("an event taken down does not say why", () => {
  const push = notificationPush({
    ...notification,
    kind: "event_taken_down",
    other_user_id: null,
    other_name: null,
    group_title: "Dîner",
  }, "n1")!;
  assertEquals(push.title, "Dîner");
  assertEquals(push.body, "Ton événement a été supprimé.");
  assertEquals(push.data, { type: "event_taken_down", notification_id: "n1" });
});

Deno.test("a post taken down does not say why either", () => {
  const push = notificationPush({
    ...notification,
    kind: "post_taken_down",
    other_user_id: null,
    other_name: null,
  }, "n1")!;
  assertEquals(push.title, "Evasion");
  assertEquals(push.body, "Un de tes posts a été supprimé.");
  assertEquals(push.data, { type: "post_taken_down", notification_id: "n1" });
});

Deno.test("a kind unknown to this function is not pushed", () => {
  assertEquals(notificationPush({ ...notification, kind: "new" }, "n1"), null);
});

Deno.test("a message of a group names the sender and the group", () => {
  const push = messagePush({
    token: "t1",
    platform: "android",
    conversation_id: "c1",
    conversation_kind: "group",
    sender_name: "Léa",
    group_id: "g1",
    group_title: "Révisions",
    group_kind: "private",
    body: "On  révise\nce soir ?",
  });
  assertEquals(push.title, "Léa · Révisions");
  assertEquals(push.body, "On révise ce soir ?");
  assertEquals(push.collapseId, "c1");
  assertEquals(push.data, {
    type: "message",
    conversation_id: "c1",
    group_id: "g1",
    group_kind: "private",
  });
});

Deno.test("a long text is cut, emojis whole", () => {
  const text = shorten("👋".repeat(300));
  assertEquals([...text].length, 200);
  assertEquals(text.endsWith("👋…"), true);
});

Deno.test("pushes of a conversation replace each other", () => {
  const message = fcmMessage({
    token: "t1",
    title: "Léa",
    body: "Salut",
    data: {},
    collapseId: "c1",
  }) as {
    android: { notification: { tag: string } };
    apns: { headers: Record<string, string> };
  };
  assertEquals(message.android.notification.tag, "c1");
  assertEquals(message.apns.headers["apns-collapse-id"], "c1");
});

Deno.test("a service account without its key is refused", () => {
  assertEquals(parseServiceAccount('{"project_id": "p"}'), null);
  assertEquals(parseServiceAccount("not json"), null);
});
