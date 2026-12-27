const functions = require("firebase-functions/v1");
const admin = require("firebase-admin");
const { FieldValue } = require("firebase-admin/firestore");

admin.initializeApp();

/** Sends a data-only push to one person's phone, if it's registered. */
async function push(userId, data) {
  if (!userId) return;

  const ref = admin.firestore().collection("users").doc(userId);
  const user = await ref.get();
  const token = user.exists && user.data().fcmToken;
  if (!token) {
    functions.logger.warn("No phone registered for user", userId);
    return;
  }

  try {
    await admin.messaging().send({
      token,
      // Worthless once the caller has given up, so don't deliver it late.
      android: { priority: "high", ttl: 40 * 1000 },
      data,
    });
  } catch (error) {
    if (error.code !== "messaging/registration-token-not-registered") throw error;
    // The app was uninstalled. Forget the phone unless it has registered again.
    const now = await ref.get();
    if (now.data()?.fcmToken === token) {
      await ref.update({ fcmToken: FieldValue.delete() });
    }
  }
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
