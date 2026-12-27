/// The values `calls/{id}.status` can hold, and the rules for reading them.
///
/// Kept free of Flutter and Firebase so the rules can be unit tested.
abstract final class CallStatus {
  static const calling = 'calling';
  static const accepted = 'accepted';
  static const connected = 'connected';

  static const ended = 'ended';
  static const missed = 'missed';
  static const rejected = 'rejected';
  static const cancelled = 'cancelled';
  static const busy = 'busy';
  static const failed = 'failed';

  /// Both people called each other at once, and this call gave way to the
  /// other one.
  static const merged = 'merged';

  /// Declined with a message.
  static const replied = 'callback_later';

  static const terminal = {
    ended,
    missed,
    rejected,
    cancelled,
    busy,
    failed,
    merged,
    replied,
  };

  static bool isTerminal(String? status) => terminal.contains(status);

  /// Statuses that mean "you never got to answer this one".
  static const missedByReceiver = [missed, cancelled, busy];
}

/// Where a call is right now.
enum CallPhase {
  /// The call has been placed but hasn't reached the other phone.
  dialing,

  /// The other phone is ringing.
  ringing,

  /// Answered; media is being set up.
  connecting,

  /// Both sides can hear each other.
  active,

  /// The connection dropped and we're trying to get it back.
  reconnecting,
  ended,
}

/// Why a call finished.
enum EndReason {
  completed,
  cancelled,
  declined,
  replied,
  busy,
  noAnswer,
  failed,
  noMicrophone,
}

/// How long the caller lets it ring.
const ringTimeout = Duration(seconds: 40);

/// How long to wait for media once a call is answered.
const connectTimeout = Duration(seconds: 30);

/// How long to keep trying after the connection drops, how soon to start, and
/// how often to try again.
const reconnectTimeout = Duration(seconds: 45);
const firstRestartAfter = Duration(seconds: 2);
const nextRestartAfter = Duration(seconds: 8);

/// The receiver stops ringing by itself a little after the caller should have
/// given up, in case the caller's phone died.
const ringLimit = Duration(seconds: 50);

/// When two people call each other at the same moment, both phones have to
/// pick the same call to keep, without asking each other. Returns true if it's
/// the one [myId] placed.
bool keepsOwnCall({required String myId, required String theirId}) =>
    myId.compareTo(theirId) < 0;

/// An unanswered call older than this was abandoned (the caller's app was
/// killed, say), so it shouldn't make the phone ring.
const staleAfter = Duration(seconds: 60);

bool isStale(DateTime? createdAt, DateTime now) =>
    createdAt != null && now.difference(createdAt) > staleAfter;

EndReason endReasonFor(String status, {required bool wasConnected}) {
  switch (status) {
    case CallStatus.rejected:
      return EndReason.declined;
    case CallStatus.replied:
      return EndReason.replied;
    case CallStatus.busy:
      return EndReason.busy;
    case CallStatus.missed:
      return EndReason.noAnswer;
    case CallStatus.cancelled:
      return EndReason.cancelled;
    case CallStatus.failed:
      return EndReason.failed;
    default:
      return wasConnected ? EndReason.completed : EndReason.cancelled;
  }
}

/// What goes in the call history for [reason].
String logStatusFor(EndReason reason) {
  switch (reason) {
    case EndReason.completed:
      return 'completed';
    case EndReason.cancelled:
      return 'cancelled';
    case EndReason.declined:
      return 'rejected';
    case EndReason.replied:
      return CallStatus.replied;
    case EndReason.busy:
      return 'busy';
    case EndReason.noAnswer:
      return 'missed';
    case EndReason.failed:
    case EndReason.noMicrophone:
      return 'failed';
  }
}
