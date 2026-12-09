import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

abstract class RoomSocket {
  Stream<dynamic> get messages;
  Future<void> get done;
  bool get isOpen;
  int? get closeCode;
  String? get closeReason;

  void send(String message);
  Future<void> close([int code = 1000, String reason = '']);
}

abstract class RoomSocketConnector {
  Future<RoomSocket> connect(Uri uri);
}

class WebSocketChannelConnector implements RoomSocketConnector {
  const WebSocketChannelConnector();

  @override
  Future<RoomSocket> connect(Uri uri) async {
    final channel = WebSocketChannel.connect(uri);
    await channel.ready;
    return _ChannelRoomSocket(channel);
  }
}

class _ChannelRoomSocket implements RoomSocket {
  _ChannelRoomSocket(this._channel) {
    unawaited(_channel.sink.done.then((_) => _closed = true));
  }

  final WebSocketChannel _channel;
  bool _closed = false;

  @override
  Stream<dynamic> get messages => _channel.stream;

  @override
  Future<void> get done => _channel.sink.done;

  @override
  bool get isOpen => !_closed && _channel.closeCode == null;

  @override
  int? get closeCode => _channel.closeCode;

  @override
  String? get closeReason => _channel.closeReason;

  @override
  void send(String message) => _channel.sink.add(message);

  @override
  Future<void> close([int code = 1000, String reason = '']) async {
    _closed = true;
    try {
      await _channel.sink.close(code, reason);
      await _channel.sink.done;
    } catch (_) {
      // The peer may already have closed the transport.
    }
  }
}
