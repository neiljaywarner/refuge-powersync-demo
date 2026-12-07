import 'dart:io';

import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:test/test.dart';

// Signed by the test certificate in fixtures/. That key is not a credential.
const _good =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoiZGVtby1wcm9qZWN0IiwiaXNzIjoiaHR0cHM6Ly9zZWN1cmV0b2tlbi5nb29nbGUuY29tL2RlbW8tcHJvamVjdCIsImV4cCI6MTc5NjU2MjAwMH0.e9kDKung559f-F4YWXlY5e9LsxPICbGyIiMqB1O6GUo4Dn7wcDFGw-2TcCjbjOj9MKJVWykyTCQBdkkdvNzkypmpIa0EjGB59fMEvFjvBulMNOXrPAqLWH2NxbV51AZwoIITrt1qSfSylWhu5YYXpxnGS_dKvXGTYU5iZsJJAzMoje8txqnBsleGwABW6QKyjzjrEF5CfD9SdTpQ4Wu_7K0b7DxRjNPZQEyN5kfafj6URZgkGiYLohqIoALPHdGyl3FKBuNAiyKR5bVViwwQlNdol0VN6q3BkiWhu7jv3iq4oDeGxR4ooqabquXA_x2c-4WngiDi4EHWKqFs5vLDPQ';
const _wrongAud =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoib3RoZXItcHJvamVjdCIsImlzcyI6Imh0dHBzOi8vc2VjdXJldG9rZW4uZ29vZ2xlLmNvbS9kZW1vLXByb2plY3QiLCJleHAiOjE3OTY1NjIwMDB9.aFSHOfHuEOvoSs8ZyeVytzn60-iXEJTuZNh6qhZBmr8GDXEB3vqMel0tLxOb_WLw9FbjSLVtilyo5JBfWGcQMjYnVs6UCk4ZhkwvCW13ENSKh5k5sopmg7v6NAFXwFo8sPq3EmDn1RW9bGoQKN66XLoojuGrfLy6gVd-oJ--V5WABpNPIVBTJYnYm4xKIcbBhL7tTZG3MekgtRxmZmIRpXp9YrWoXmc1YUohaOse7iubUQMiLFwsumuud9UIehKRlO2JuCg2ObwOW4GrpNoZmKv4nRph_j7OExs8im-mQK_JyoSMzCSqW6DW5Nn_Fzi9MGnL3Mekf6nHJi69ve4-9Q';
const _wrongIss =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoiZGVtby1wcm9qZWN0IiwiaXNzIjoiaHR0cHM6Ly9leGFtcGxlLmludmFsaWQvb3RoZXIiLCJleHAiOjE3OTY1NjIwMDB9.SWL_6u0wX58NgivB9b2dB5yOnFZD7e3mQ3zdthhhLDySoCRVawHjj3-q9xp6FVSeigyN5RnxSa9k-iuEHy0PJZpHyxpGOW5Z2i4kRl3kgleuWzxhV_uc1MoXjHk4Hm_P79wdDsyk-kp8fXihQE9ZfkzfVYrwv2dT_aORXXLwZewhDlgAOLmbisjj1kKZl_d95F2sWqfji-6uwlYSk1TRNjz-_uOCUj09ayzjaAPy3qqcT1Sv-04UxDp3X_SRRZDhl9gK31fylNwxdNgxM-cuPCTIV1c6zQFIGQX1uAqyKZ_g-WAMf-fXfzpQgMD0gRTxLK-Q1ay6QXEqXFXvvR2Okw';
const _expired =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoiZGVtby1wcm9qZWN0IiwiaXNzIjoiaHR0cHM6Ly9zZWN1cmV0b2tlbi5nb29nbGUuY29tL2RlbW8tcHJvamVjdCIsImV4cCI6MTc5NjU1MTIwMH0.NHPkZa493pblJHdjaCfL8G5Gs2Elt11hjq6U8JLX3gKObZeShmo20AYiIBTh0l1TQH0-2RETFnc80Je9yUijIwoEgra7naalMdgDrhS0-mJ5QX8M9uF638qW3GehLVL-cMm2EOsv8qjWgV6unPAx07AszBQJYtVKNtcvCtTn-dAGSKr2EIuLKkD7bpg_tXUZOEM8ypvHxOiIxkWsHmc9aQ-6XiaFKG5eTnB1mT8usUV3nEv6Ebv3BosG1nD4wxINcue_y1VrpAiQgQ9A6qs2soa3A-PQJMdUlCzAPzPI9AGg412fvnTACCXBRDhIm3fUmuUJUlrqw-pI1xteabxYWg';

void main() {
  final cert = File('test/fixtures/firebase_test_cert.pem').readAsStringSync();
  final verifier = FirebaseIdTokenVerifier(
    projectId: 'demo-project',
    certificates: {'test-key': cert},
    clock: () => DateTime.utc(2026, 12, 6, 12),
  );

  test('a valid firebase token yields its sub', () {
    expect(verifier.verify(_good).uid, 'uid-123');
  });

  test('a bad signature is rejected', () {
    final parts = _good.split('.');
    final tampered = '${parts[0]}.${parts[1]}.aaaa';
    expect(
      () => verifier.verify(tampered),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('the wrong audience is rejected', () {
    expect(
      () => verifier.verify(_wrongAud),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('the wrong issuer is rejected', () {
    expect(
      () => verifier.verify(_wrongIss),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('an expired token is rejected', () {
    expect(
      () => verifier.verify(_expired),
      throwsA(isA<FirebaseTokenException>()),
    );
  });
}
