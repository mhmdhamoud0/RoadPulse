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

export function buildText(push: Push) {
  return {
    title: titles[push.severity] ?? "Traffic nearby",
    body: push.place_name
      ? `${push.place_name}, confirmed by other drivers`
      : "Confirmed by other drivers",
  };
}

/** Someone who was offline should not get it after the jam is over. */
export function secondsLeft(push: Push, now = Date.now()) {
  return Math.max(Math.floor((Date.parse(push.expires_at) - now) / 1000), 0);
}

/** The Firebase message for one confirmed traffic report. */
export function buildMessage(push: Push, now = Date.now()) {
  return {
    message: {
      topic: push.topic,
      notification: buildText(push),
      android: { priority: "HIGH", ttl: `${secondsLeft(push, now)}s` },
    },
  };
}
