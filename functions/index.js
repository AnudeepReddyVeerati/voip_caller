const functions = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();

/** Sends a data-only push to one person's phone, if it's registered. */
async function push(userId, data) {
  if (!userId) return;

  const user = await admin.firestore().collection("users").doc(userId).get();
  const token = user.exists && user.data().fcmToken;
  if (!token) {
    functions.logger.warn("No phone registered for user", userId);
    return;
  }

  await admin.messaging().send({
    token,
    // Worthless once the caller has given up, so don't deliver it late.
    android: { priority: "high", ttl: 40 * 1000 },
    data,
  });
}

/** A new call: ring the other phone. */
exports.sendCallNotification = functions.firestore
  .document("calls/{callId}")
  .onCreate(async (snapshot, context) => {
    const call = snapshot.data() || {};
    await push(call.receiverId, {
      type: "call",
      callId: context.params.callId,
      callType: call.callType || "audio",
      callerId: call.callerId || "",
      callerName: call.callerName || "",
      callerEmail: call.callerEmail || "",
    });
  });

/** The call ended before it was answered: stop the other phone ringing. */
exports.sendCallEnded = functions.firestore
  .document("calls/{callId}")
  .onUpdate(async (change, context) => {
    const before = change.before.data() || {};
    const after = change.after.data() || {};
    const missed = ["cancelled", "missed", "busy"].includes(after.status);
    if (before.status !== "calling" || !missed) return;

    await push(after.receiverId, {
      type: "call_ended",
      missed: "true",
      callId: context.params.callId,
      callerName: after.callerName || "",
      callerEmail: after.callerEmail || "",
    });
  });
