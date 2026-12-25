export type Push = {
  topic: string;
  severity: string;
  place_name: string | null;
  expires_at: string;
};

const titles: Record<string, string> = {
  slow: "Slow traffic nearby",
  heavy: "Heavy traffic nearby",
  blocked: "Road blocked nearby",
};

/** The Firebase message for one confirmed traffic report. */
export function buildMessage(push: Push, now = Date.now()) {
  const seconds = Math.floor((Date.parse(push.expires_at) - now) / 1000);
  return {
    message: {
      topic: push.topic,
      notification: {
        title: titles[push.severity] ?? "Traffic nearby",
        body: push.place_name
          ? `${push.place_name}, confirmed by other drivers`
          : "Confirmed by other drivers",
      },
      android: {
        priority: "HIGH",
        // A phone that was offline should not get it after the jam is over.
        ttl: `${Math.max(seconds, 0)}s`,
      },
    },
  };
}
