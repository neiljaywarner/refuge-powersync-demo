import 'package:serverpod/serverpod.dart';

class RootRoute extends Route {
  @override
  Future<Result> handleCall(Session session, Request request) async =>
      Response.ok(
        body: Body.fromString(
          'refuge_ps_server',
          mimeType: MimeType.plainText,
        ),
      );
}
