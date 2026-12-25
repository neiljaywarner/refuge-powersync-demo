import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One feature a guest or member can vote for.
class FeatureVoteItem {
  /// Creates a feature vote row.
  const FeatureVoteItem({
    required this.id,
    required this.title,
    required this.description,
    required this.voteCount,
    required this.hasVoted,
  });

  /// Stable feature id.
  final String id;

  /// Short title shown on the voting card.
  final String title;

  /// One-line explanation of the feature.
  final String description;

  /// Shared tally for this feature.
  final int voteCount;

  /// Whether the current voter already has a recorded vote.
  final bool hasVoted;

  /// Copies with selective overrides.
  FeatureVoteItem copyWith({int? voteCount, bool? hasVoted}) => FeatureVoteItem(
    id: id,
    title: title,
    description: description,
    voteCount: voteCount ?? this.voteCount,
    hasVoted: hasVoted ?? this.hasVoted,
  );
}

/// Private feedback captured from the sheet.
class FeedbackSubmission {
  /// Creates a feedback submission.
  const FeedbackSubmission({
    required this.message,
    required this.optionalContact,
    required this.createdAt,
    required this.tenantId,
    required this.voterId,
  });

  /// Note body.
  final String message;

  /// Optional email or phone. Null when the sender left it blank.
  final String? optionalContact;

  /// UTC timestamp of the send.
  final DateTime createdAt;

  /// Tenant that owns this private note.
  final String tenantId;

  /// Voter that owns this private note.
  final String voterId;

  /// Whether [session] is the owner of this submission.
  bool ownedBy(VoteFeedbackSession session) =>
      tenantId == session.tenantId && voterId == session.voterId;
}

/// Tenant and voter identity for idempotent votes.
class VoteFeedbackSession {
  /// Creates a vote session.
  const VoteFeedbackSession({required this.tenantId, required this.voterId});

  /// Tenant slug or id.
  final String tenantId;

  /// Guest or member id. Repeat votes reuse this id.
  final String voterId;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is VoteFeedbackSession &&
          other.tenantId == tenantId &&
          other.voterId == voterId;

  @override
  int get hashCode => Object.hash(tenantId, voterId);
}

/// Sheet and tally state for [VoteFeedbackController].
class VoteFeedbackState {
  /// Creates vote and feedback state.
  const VoteFeedbackState({
    required this.features,
    required this.submittedFeedback,
    this.submitting = false,
    this.contactError,
    this.messageError,
    this.successMessage,
  });

  /// Feature cards with the current voter's flags.
  final List<FeatureVoteItem> features;

  /// Private notes owned by the current session, oldest first.
  final List<FeedbackSubmission> submittedFeedback;

  /// True while a send is in flight.
  final bool submitting;

  /// User-facing optional-contact error, if any.
  final String? contactError;

  /// User-facing message error, if any.
  final String? messageError;

  /// Success copy after a private send.
  final String? successMessage;

  /// Feature row for [id].
  FeatureVoteItem featureById(String id) =>
      features.firstWhere((feature) => feature.id == id);

  /// Copies with selective overrides.
  VoteFeedbackState copyWith({
    List<FeatureVoteItem>? features,
    List<FeedbackSubmission>? submittedFeedback,
    bool? submitting,
    Object? contactError = _keep,
    Object? messageError = _keep,
    Object? successMessage = _keep,
  }) => VoteFeedbackState(
    features: features ?? this.features,
    submittedFeedback: submittedFeedback ?? this.submittedFeedback,
    submitting: submitting ?? this.submitting,
    contactError: identical(contactError, _keep)
        ? this.contactError
        : contactError as String?,
    messageError: identical(messageError, _keep)
        ? this.messageError
        : messageError as String?,
    successMessage: identical(successMessage, _keep)
        ? this.successMessage
        : successMessage as String?,
  );
}

const _keep = Object();

/// Deterministic vote id so a repeat vote cannot inflate the tally.
String deterministicVoteId({
  required String tenantId,
  required String featureId,
  required String voterId,
}) {
  final payload = utf8.encode('$tenantId\u001f$featureId\u001f$voterId');
  final digest = sha256.convert(payload).bytes;
  final bytes = Uint8List.fromList(digest.sublist(0, 16));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _phoneCharsPattern = RegExp(r'^\+?[0-9\s().-]+$');
final _nonDigitPattern = RegExp(r'\D');
const _minPhoneDigits = 7;
const _maxPhoneDigits = 15;

/// True when [value] is a phone number with enough digits, ignoring punctuation.
bool isValidPhoneContact(String value) {
  if (!_phoneCharsPattern.hasMatch(value)) return false;
  final digits = value.replaceAll(_nonDigitPattern, '');
  return digits.length >= _minPhoneDigits && digits.length <= _maxPhoneDigits;
}

/// Returns null when [value] is blank, an email, or a phone number.
String? validateOptionalContact(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  if (_emailPattern.hasMatch(trimmed) || isValidPhoneContact(trimmed)) {
    return null;
  }
  return 'Enter a valid email or phone number, or leave this blank.';
}

/// In-memory vote tally and private feedback inbox for Phase 1.
class VoteFeedbackStore {
  /// Isolated store for tests and the local demo slice.
  VoteFeedbackStore.memory({List<FeatureVoteItem>? features})
    : _catalog = List<FeatureVoteItem>.unmodifiable(
        features ?? defaultFeatureVoteItems,
      );

  final List<FeatureVoteItem> _catalog;
  final Map<String, Set<String>> _voteIdsByFeature = {};
  final List<FeedbackSubmission> _submittedFeedback = [];

  /// Accepted private feedback from every session, oldest first.
  List<FeedbackSubmission> get submittedFeedback =>
      List<FeedbackSubmission>.unmodifiable(_submittedFeedback);

  /// Private notes owned by [session], oldest first.
  List<FeedbackSubmission> submittedFeedbackFor(VoteFeedbackSession session) =>
      List<FeedbackSubmission>.unmodifiable(
        _submittedFeedback.where((submission) => submission.ownedBy(session)),
      );

  /// Snapshot of tallies and this session's private notes.
  VoteFeedbackState snapshot(VoteFeedbackSession session) => VoteFeedbackState(
    features: [
      for (final feature in _catalog)
        feature.copyWith(
          voteCount: _voteIdsByFeature[feature.id]?.length ?? 0,
          hasVoted:
              _voteIdsByFeature[feature.id]?.contains(
                deterministicVoteId(
                  tenantId: session.tenantId,
                  featureId: feature.id,
                  voterId: session.voterId,
                ),
              ) ??
              false,
        ),
    ],
    submittedFeedback: submittedFeedbackFor(session),
  );

  /// Records an idempotent vote for [session] on [featureId].
  void castVote({
    required VoteFeedbackSession session,
    required String featureId,
  }) {
    final voteId = deterministicVoteId(
      tenantId: session.tenantId,
      featureId: featureId,
      voterId: session.voterId,
    );
    _voteIdsByFeature.putIfAbsent(featureId, () => <String>{}).add(voteId);
  }

  /// Toggles the current voter's vote without creating a second id.
  void toggleVote({
    required VoteFeedbackSession session,
    required String featureId,
  }) {
    final voteId = deterministicVoteId(
      tenantId: session.tenantId,
      featureId: featureId,
      voterId: session.voterId,
    );
    final votes = _voteIdsByFeature.putIfAbsent(featureId, () => <String>{});
    if (!votes.add(voteId)) votes.remove(voteId);
  }

  /// Appends a validated private submission owned by [session].
  void addFeedback({
    required VoteFeedbackSession session,
    required FeedbackSubmission submission,
  }) => _submittedFeedback.add(
    FeedbackSubmission(
      message: submission.message,
      optionalContact: submission.optionalContact,
      createdAt: submission.createdAt,
      tenantId: session.tenantId,
      voterId: session.voterId,
    ),
  );

  /// Drops votes and private notes for [session] while leaving other sessions.
  void resetSession(VoteFeedbackSession session) {
    for (final feature in _catalog) {
      _voteIdsByFeature[feature.id]?.remove(
        deterministicVoteId(
          tenantId: session.tenantId,
          featureId: feature.id,
          voterId: session.voterId,
        ),
      );
    }
    _submittedFeedback.removeWhere((submission) => submission.ownedBy(session));
  }

  /// Clears every vote and private note in this in-memory store.
  void reset() {
    _voteIdsByFeature.clear();
    _submittedFeedback.clear();
  }
}

/// Default local feature cards for the Vote & Feedback sheet.
const defaultFeatureVoteItems = <FeatureVoteItem>[
  FeatureVoteItem(
    id: 'quiet-hours',
    title: 'Quiet hours',
    description: 'Mute alerts overnight.',
    voteCount: 0,
    hasVoted: false,
  ),
  FeatureVoteItem(
    id: 'larger-type',
    title: 'Larger type',
    description: 'Increase default text size.',
    voteCount: 0,
    hasVoted: false,
  ),
];

/// Shared Phase 1 vote store.
final voteFeedbackStoreProvider = Provider<VoteFeedbackStore>(
  (ref) => VoteFeedbackStore.memory(),
);

/// Active tenant and voter for the sheet.
final voteFeedbackSessionProvider = Provider<VoteFeedbackSession>(
  (ref) => const VoteFeedbackSession(tenantId: 'demo-tenant', voterId: 'guest'),
);

/// Idempotent votes and private feedback validation.
class VoteFeedbackController extends Notifier<VoteFeedbackState> {
  var _submitInFlight = false;
  var _disposed = false;

  VoteFeedbackStore get _store => ref.read(voteFeedbackStoreProvider);

  VoteFeedbackSession get _session => ref.read(voteFeedbackSessionProvider);

  @override
  VoteFeedbackState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    ref.watch(voteFeedbackStoreProvider);
    ref.watch(voteFeedbackSessionProvider);
    return _store.snapshot(_session);
  }

  /// Reloads tallies from the store after another voter finishes.
  void reload() => state = _store
      .snapshot(_session)
      .copyWith(
        contactError: state.contactError,
        messageError: state.messageError,
        successMessage: state.successMessage,
        submitting: state.submitting,
      );

  /// Records a vote. A second call from the same voter is a no-op.
  Future<void> castVote(String featureId) async {
    _store.castVote(session: _session, featureId: featureId);
    reload();
  }

  /// Adds or removes the current voter's vote.
  Future<void> toggleVote(String featureId) async {
    _store.toggleVote(session: _session, featureId: featureId);
    reload();
  }

  /// Validates optional contact, then stores private feedback.
  Future<bool> submitFeedback({
    required String message,
    String? optionalContact,
  }) async {
    if (_submitInFlight) return false;
    final contactError = validateOptionalContact(optionalContact);
    final trimmed = message.trim();
    final messageError = trimmed.isEmpty
        ? 'Write a short note before sending.'
        : null;
    if (contactError != null || messageError != null) {
      state = state.copyWith(
        contactError: contactError,
        messageError: messageError,
        successMessage: null,
      );
      return false;
    }
    final session = _session;
    final store = _store;
    _submitInFlight = true;
    state = state.copyWith(
      submitting: true,
      contactError: null,
      messageError: null,
      successMessage: null,
    );
    try {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      if (_disposed || _session != session) return false;
      final contact = optionalContact?.trim();
      store.addFeedback(
        session: session,
        submission: FeedbackSubmission(
          message: trimmed,
          optionalContact: (contact == null || contact.isEmpty)
              ? null
              : contact,
          createdAt: DateTime.now().toUtc(),
          tenantId: session.tenantId,
          voterId: session.voterId,
        ),
      );
      state = store
          .snapshot(session)
          .copyWith(
            submitting: false,
            successMessage:
                'Thanks. Your note was saved privately on this device.',
          );
      return true;
    } finally {
      _submitInFlight = false;
      if (!_disposed && state.submitting) {
        state = state.copyWith(submitting: false);
      }
    }
  }
}

/// Vote and feedback controller for the current session.
final voteFeedbackProvider =
    NotifierProvider<VoteFeedbackController, VoteFeedbackState>(
      VoteFeedbackController.new,
    );
