import 'dart:typed_data';

typedef EscprCommand = ({String name, Uint8List payload});

/// 独立于生产编码器，按协议长度消费整个作业，而不是搜索命令字符串。
/// 命令多/少一个字节、模式切换错误或数据截断都会失败。
List<List<EscprCommand>> readEscprJobs(Uint8List bytes) {
  var offset = 0;
  Never invalid(String message) =>
      throw FormatException('$message at byte $offset');

  void take(List<int> expected) {
    for (final byte in expected) {
      if (offset >= bytes.length || bytes[offset] != byte) {
        invalid('Expected ${expected.toString()}');
      }
      offset++;
    }
  }

  Uint8List payload(int length) {
    if (length < 0 || offset + length > bytes.length) {
      invalid('Truncated payload');
    }
    final result = bytes.sublist(offset, offset + length);
    offset += length;
    return result;
  }

  EscprCommand remote() {
    final name = String.fromCharCodes(payload(2));
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(name)) {
      invalid('Invalid REMOTE1 command');
    }
    final lengthBytes = payload(2);
    final length = lengthBytes[0] | lengthBytes[1] << 8;
    return (name: name, payload: payload(length));
  }

  const reset = [0x1b, 0x40];
  final enterRemote = [0x1b, 0x28, 0x52, 8, 0, 0, ...'REMOTE1'.codeUnits];
  const exitRemote = [0x1b, 0, 0, 0];
  final jobs = <List<EscprCommand>>[];
  while (offset < bytes.length) {
    take([0, 0, 0, 0x1b, 1, ...'@EJL 1284.4\n@EJL     \n'.codeUnits]);
    take(reset);
    take(enterRemote);
    final commands = <EscprCommand>[];
    for (final name in ['TI', 'JS', 'JH', 'HD', 'PP']) {
      final command = remote();
      if (command.name != name) invalid('Expected $name, got ${command.name}');
      commands.add(command);
    }
    take(exitRemote);
    take([0x1b, 0x28, 0x52, 6, 0, 0, ...'ESCPR'.codeUnits]);
    while (true) {
      take([0x1b]);
      final code = payload(1).single;
      final lengthBytes = payload(4);
      final length = ByteData.sublistView(lengthBytes)
          .getUint32(0, Endian.little);
      final name = String.fromCharCodes(payload(4));
      final expectedCode = switch (name) {
        'setq' => 0x71,
        'chku' => 0x75,
        'setj' || 'endj' => 0x6a,
        'sttp' || 'endp' => 0x70,
        'dsnd' => 0x64,
        _ => invalid('Unknown ESC/P-R command $name'),
      };
      if (code != expectedCode) invalid('Wrong command byte for $name');
      commands.add((name: name, payload: payload(length)));
      if (name == 'endj') break;
    }
    take(reset);
    take(enterRemote);
    final end = remote();
    if (end.name != 'JE' ||
        end.payload.length != 1 ||
        end.payload.single != 0) {
      invalid('Invalid job end');
    }
    commands.add(end);
    take(exitRemote);
    jobs.add(commands);
  }
  return jobs;
}
