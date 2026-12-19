import 'package:cull/core/utils/byte_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ByteFormatter.format', () {
    test('handles zero and negative byte counts', () {
      expect(ByteFormatter.format(0), '0 B');
      expect(ByteFormatter.format(-1), '0 B');
      expect(ByteFormatter.format(-4096), '0 B');
    });

    test('formats bytes below 1 KB', () {
      expect(ByteFormatter.format(1), '1 B');
      expect(ByteFormatter.format(512), '512 B');
      expect(ByteFormatter.format(1023), '1023 B');
    });

    test('formats kilobytes', () {
      expect(ByteFormatter.format(1024), '1.0 KB');
      expect(ByteFormatter.format(1536), '1.5 KB');
      expect(ByteFormatter.format(1024 * 1024 - 1), '1024.0 KB');
    });

    test('formats megabytes', () {
      expect(ByteFormatter.format(1024 * 1024), '1.0 MB');
      expect(ByteFormatter.format((42.6 * 1024 * 1024).round()), '42.6 MB');
    });

    test('formats gigabytes and very large files', () {
      const oneGb = 1024 * 1024 * 1024;
      expect(ByteFormatter.format(oneGb), '1.00 GB');
      expect(ByteFormatter.format((2.5 * oneGb).round()), '2.50 GB');
      expect(ByteFormatter.format(1024 * oneGb), '1.00 TB');
      expect(ByteFormatter.format(3 * 1024 * oneGb), '3.00 TB');
    });
  });
}
