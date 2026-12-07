import 'dart:io';

import 'package:serverpod_cloud_storage/serverpod_cloud_storage.dart';

import 'src/auth/firebase_certificates.dart';
import 'src/cache_busting.dart';
import 'src/generated/serverpod.dart';
import 'src/web/routes/crud_route.dart';
import 'src/web/routes/health_route.dart';
import 'src/web/routes/root.dart';
import 'src/web/routes/token_route.dart';

/// The starting point of the Serverpod server.
void run(List<String> args) async {
  // Initialize Serverpod. The generated Serverpod class is already connected
  // with your project's generated code.
  final pod = Serverpod(args);

  // Setup a default page at the web root.
  // These are used by the default page.
  pod.webServer.addRoute(HealthRoute(), '/healthz');
  pod.webServer.addRoute(RootRoute(), '/');
  pod.webServer.addRoute(RootRoute(), '/index.html');
  pod.webServer.addRoute(
    TokenRoute(
      projectId: Platform.environment['FIREBASE_PROJECT_ID'] ?? '',
      jwtKeyB64Url: Platform.environment['PS_JWK_K'] ?? '',
      loadCertificates: fetchSecureTokenCertificates,
    ),
    '/api/auth/token',
  );
  pod.webServer.addRoute(
    CrudRoute(jwtKeyB64Url: Platform.environment['PS_JWK_K'] ?? ''),
    '/api/crud/:table/:id',
  );

  // Serve all files in the web/static relative directory under /web.
  // These are used by the default web page.
  pod.webServer.addRoute(
    StaticRoute.withCacheBusting(cacheBustingConfig),
    cacheBustingConfig.mountPrefix,
  );

  // Configure cloud storage.
  // This setup works with Serverpod Cloud without extra configuration.
  // If you want to use a custom provider for cloud storage, replace these
  // with your preferred provider.
  pod.addCloudStorage(
    await ServerpodCloudProvider.private(
      fallback: () => DatabaseCloudStorage('private'),
    ),
  );
  pod.addCloudStorage(
    await ServerpodCloudProvider.public(
      fallback: () => DatabaseCloudStorage('public'),
    ),
  );

  // Start the server.
  await pod.start();
}
