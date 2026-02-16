const functions = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();

exports.sendCallNotification = functions.firestore
  .document("calls/{callId}")
  .onCreate(async (snapshot, context) => {
    const data = snapshot.data() || {};
    const receiverId = data.receiverId;

    if (!receiverId) {
      functions.logger.warn("Missing receiverId on call doc", context.params.callId);
      return null;
    }

    const userDoc = await admin.firestore()
      .collection("users")
      .doc(receiverId)
      .get();

    const token = userDoc.data() && userDoc.data().fcmToken;
    if (!token) {
      functions.logger.warn("Receiver has no fcmToken", receiverId);
      return null;
    }

    const callType = data.callType || "audio";
    const callerId = data.callerId || "";
    const callerEmail = data.callerEmail || "";

    const message = {
      token,
      android: { priority: "high" },
      data: {
        type: "call",
        callId: context.params.callId,
        callType,
        callerId,
        callerEmail,
      },
    };

    await admin.messaging().send(message);
    return null;
  });
