import 'dart:async';
import 'package:dio/dio.dart';
import '../../data/models/sim_call.dart';
import '../../data/repositories/sim_calls_repository.dart';
import 'advanced_dialer.dart';

class SimSync {
  final CallsGateway api;
  final AttemptQueue queue;
  final String owner;

  SimSync(this.api, this.queue, this.owner);

  static final _updates = StreamController<String>.broadcast();
  static Stream<String> get updates => _updates.stream;
  static final _flights = <String, Future<bool>>{};

  Future<bool> flush() => _flights.putIfAbsent(
    owner,
    () => _flush().whenComplete(() {
      _flights.remove(owner);
    }),
  );

  Future<bool> _flush() async {
    var changed = false;
    for (final row in await queue.pending()) {
      final Json body = Map<String, dynamic>.from(row['body'] as Map);
      final String id = body['client_call_id'];
      final List events = row['events'];
      final isIncoming = body['direction'] == 'incoming';
      final rawToken = row['activation_token'];
      final String? activationToken =
          isIncoming && rawToken is String && rawToken.isNotEmpty
          ? rawToken
          : null;
      final rawFrom = row['from_number'];
      final String? fromNumber =
          !isIncoming &&
              rawFrom is String &&
              RegExp(r'^\+[1-9][0-9]{1,14}$').hasMatch(rawFrom)
          ? rawFrom
          : null;
      int? server = row['server'];
      final done = row['done'] == true && events.isNotEmpty;

      // Incoming create body must never include from_number or to_number.
      if (isIncoming) {
        body.remove('from_number');
        body.remove('to_number');
      }

      try {
        await api.checkSession();
        if (server == null && row['sent'] == true && done) {
          try {
            await api.events(
              id,
              events,
              fromNumber: isIncoming ? null : fromNumber,
            );
            await queue.mark(id, 'ack');
            changed = true;
            continue;
          } on DioException catch (e) {
            if (e.response?.statusCode != 404) rethrow;
          }
        }
        if (server == null) {
          if (isIncoming && activationToken == null) {
            // Cannot create an incoming call without the activation token.
            await queue.mark(id, 'block');
            continue;
          }
          await queue.mark(id, 'sent');
          server = await api.create(
            body,
            activationToken: isIncoming ? activationToken : null,
          );
          await queue.mark(id, 'saved', server);
          changed = true;
        }
        if (done) {
          // Events never carry X-Sim-Activation-Token, and incoming events never carry from_number.
          await api.events(
            server,
            events,
            fromNumber: isIncoming ? null : fromNumber,
          );
          await queue.mark(id, 'ack');
          changed = true;
        }
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        if (status == 409 || status == 422) {
          await queue.mark(id, 'block');
          continue;
        }
        if (status == 403 || status == 404) continue;
        rethrow;
      }
    }
    if (changed) _updates.add(owner);
    return changed;
  }
}
