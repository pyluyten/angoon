import 'package:angoon/git_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Git dates use local calendar time in winter and summer', () {
    for (final month in [1, 7]) {
      final local = DateTime(2027, month, 2, 0, 7, 59);
      final seconds = local.millisecondsSinceEpoch ~/ 1000;
      expect(formatGitDate(seconds), '2027-0$month-02 00:07');
    }
  });

  test('Invalid Git dates do not overflow the display', () {
    expect(formatGitDate(-8640000000001), 'Unknown date');
    expect(formatGitDate(8640000000001), 'Unknown date');
  });
}
