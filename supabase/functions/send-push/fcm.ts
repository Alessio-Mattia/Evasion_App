// Sending through Firebase Cloud Messaging (HTTP v1), with the Firebase
// service account kept in the FIREBASE_SERVICE_ACCOUNT secret. The access
// token is signed here with WebCrypto: no Google library needed.

/** One push to one device. */
export interface Push {
  token: string;
  title: string;
  body: string;
  /** Read by the app to open the right screen. */
  data: Record<string, string>;
  /** Pushes with the same id replace each other on the phone. */
  collapseId?: string;
}

/** The fields of a Firebase service account key that are used. */
export interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

const TOKEN_URL = "https://oauth2.googleapis.com/token";
const SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

// Kept between calls while the function stays warm.
let cachedToken: { value: string; expiresAt: number } | null = null;

/** The service account in [json], or null when it lacks a field. */
export function parseServiceAccount(json: string): ServiceAccount | null {
  try {
    const account = JSON.parse(json) as Partial<ServiceAccount>;
    if (
      typeof account.project_id === "string" &&
      typeof account.client_email === "string" &&
      typeof account.private_key === "string"
    ) {
      return account as ServiceAccount;
    }
  } catch {
    // Reported below.
  }
  return null;
}

/** The FCM message of [push]. */
export function fcmMessage(push: Push): Record<string, unknown> {
  const collapse = push.collapseId;
  return {
    token: push.token,
    notification: { title: push.title, body: push.body },
    data: push.data,
    android: {
      priority: "high",
      notification: collapse ? { tag: collapse } : {},
    },
    apns: {
      headers: collapse ? { "apns-collapse-id": collapse } : {},
      payload: {
        aps: collapse
          ? { sound: "default", "thread-id": collapse }
          : { sound: "default" },
      },
    },
  };
}

/** Sends [pushes]; returns how many went, and the tokens FCM no longer
 * knows, to forget. A push that fails otherwise is only logged. */
export async function sendAll(
  account: ServiceAccount,
  pushes: Push[],
): Promise<{ sent: number; stale: string[] }> {
  if (pushes.length === 0) return { sent: 0, stale: [] };
  const accessToken = await getAccessToken(account);
  const url =
    `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`;

  const outcomes = await Promise.all(pushes.map(async (push) => {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ message: fcmMessage(push) }),
    });
    if (response.ok) return "sent";
    const error = await response.json().catch(() => null);
    if (response.status === 404 || fcmErrorCode(error) === "UNREGISTERED") {
      return "stale";
    }
    console.error("push not sent", { status: response.status, error });
    return "failed";
  }));

  return {
    sent: outcomes.filter((outcome) => outcome === "sent").length,
    stale: pushes
      .filter((_, index) => outcomes[index] === "stale")
      .map((push) => push.token),
  };
}

function fcmErrorCode(error: unknown): string | undefined {
  const details = (error as { error?: { details?: unknown[] } } | null)?.error
    ?.details;
  if (!Array.isArray(details)) return undefined;
  for (const detail of details) {
    const { errorCode } = (detail ?? {}) as { errorCode?: unknown };
    if (typeof errorCode === "string") return errorCode;
  }
  return undefined;
}

async function getAccessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.expiresAt - 60 > now) {
    return cachedToken.value;
  }

  const unsigned = [
    base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" })),
    base64Url(JSON.stringify({
      iss: account.client_email,
      scope: SCOPE,
      aud: TOKEN_URL,
      iat: now,
      exp: now + 3600,
    })),
  ].join(".");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemToDer(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );

  const response = await fetch(TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${base64Url(new Uint8Array(signature))}`,
    }),
  });
  if (!response.ok) {
    throw new Error(`Google refused the access token: ${response.status}`);
  }
  const { access_token, expires_in } = await response.json() as {
    access_token: string;
    expires_in: number;
  };
  cachedToken = { value: access_token, expiresAt: now + expires_in };
  return access_token;
}

/** The bytes of a PEM private key ("-----BEGIN PRIVATE KEY-----"). */
function pemToDer(pem: string): ArrayBuffer {
  const base64 = pem
    .replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const bytes = Uint8Array.from(atob(base64), (char) => char.charCodeAt(0));
  return bytes.buffer;
}

function base64Url(input: string | Uint8Array): string {
  const bytes = typeof input === "string"
    ? new TextEncoder().encode(input)
    : input;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(
    /=+$/,
    "",
  );
}
