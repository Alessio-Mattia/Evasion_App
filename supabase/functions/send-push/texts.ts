// What a push says, in French, from the rows of push_for_notification and
// push_for_message. Every text shown on a phone's lock screen is here.

import type { Push } from "./fcm.ts";

// Longest message text shown in a push, in characters.
const BODY_MAX = 200;

/** A row of push_for_notification. */
export interface NotificationRow {
  token: string;
  platform: string;
  kind: string;
  other_user_id: string | null;
  other_name: string | null;
  group_id: string | null;
  group_title: string | null;
}

/** A row of push_for_message. */
export interface MessageRow {
  token: string;
  platform: string;
  conversation_id: string;
  conversation_kind: string;
  sender_name: string;
  group_id: string | null;
  group_title: string | null;
  group_kind: string | null;
  body: string;
}

/** [text], cut to BODY_MAX characters, on one line. */
export function shorten(text: string): string {
  const oneLine = text.replace(/\s+/g, " ").trim();
  const characters = [...oneLine];
  return characters.length <= BODY_MAX
    ? oneLine
    : characters.slice(0, BODY_MAX - 1).join("") + "…";
}

/** The push of a notification, or null for a kind this function does not
 * know (added to the database before the function). */
export function notificationPush(
  row: NotificationRow,
  notificationId: string,
): Push | null {
  const name = row.other_name;
  const title = row.group_title ?? "Evasion";
  const text = notificationText(row.kind, name);
  if (text === null) return null;
  return {
    token: row.token,
    title: row.kind === "match" ? "Nouveau match" : title,
    body: text,
    data: compact({
      type: row.kind,
      notification_id: notificationId,
      group_id: row.group_id,
      // Only when the user may see them.
      other_user_id: name === null ? null : row.other_user_id,
    }),
  };
}

function notificationText(kind: string, name: string | null): string | null {
  switch (kind) {
    case "match":
      return `${name} et toi, c'est réciproque. Écris-lui !`;
    case "event_request":
      return `${name ?? "Quelqu'un"} demande à rejoindre ton événement.`;
    case "event_accepted":
      return "Ta demande est acceptée : tu participes à l'événement.";
    case "event_changed":
      return "L'événement a changé : vérifie le lieu et l'horaire.";
    case "event_cancelled":
      return "L'événement est annulé.";
    case "event_taken_down":
      // Not why: a lock screen can be read by others. The app says it.
      return "Ton événement a été supprimé.";
    case "event_handed_over":
      return "Tu organises maintenant cet événement.";
    case "group_invited":
      return `${name ?? "Un ami"} t'invite dans ce groupe.`;
    case "group_handed_over":
      return "Tu es maintenant l'admin de ce groupe.";
    case "post_taken_down":
      // Not why, as for an event.
      return "Un de tes posts a été supprimé.";
    default:
      return null;
  }
}

/** The push of a message: who wrote, and where for a group or an event. */
export function messagePush(row: MessageRow): Push {
  const inGroup = row.conversation_kind === "group" && row.group_title;
  return {
    token: row.token,
    title: inGroup ? `${row.sender_name} · ${row.group_title}` : row.sender_name,
    body: shorten(row.body),
    data: compact({
      type: "message",
      conversation_id: row.conversation_id,
      group_id: row.group_id,
      group_kind: row.group_kind,
    }),
    // A new message of the conversation replaces the previous push.
    collapseId: row.conversation_id,
  };
}

/** [data] without its null values: FCM data holds strings only. */
function compact(data: Record<string, string | null>): Record<string, string> {
  return Object.fromEntries(
    Object.entries(data).filter((entry): entry is [string, string] =>
      entry[1] !== null
    ),
  );
}
