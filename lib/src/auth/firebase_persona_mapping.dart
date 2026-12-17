import 'package:firebase_auth/firebase_auth.dart';

import '../ui/demo_session.dart';

/// Maps a Firebase [uid] to a valid [DemoPerson.id] in [demoPeople].
///
/// Uses a deterministic hash fallback so any authenticated Firebase user
/// resolves to a consistent demo persona without hardcoding secrets or UIDs.
String personaIdForFirebaseUid(String uid) {
  if (uid.isEmpty || demoPeople.isEmpty) return 'maya';
  final index =
      uid.codeUnits.fold<int>(0, (acc, c) => acc + c) % demoPeople.length;
  return demoPeople[index].id;
}

/// Returns the current Firebase ID token, or `null` when signed out or when
/// Firebase has not been initialized in the current runtime.
Future<String?> currentFirebaseIdToken() async {
  try {
    return await FirebaseAuth.instance.currentUser?.getIdToken();
  } catch (_) {
    return null;
  }
}
