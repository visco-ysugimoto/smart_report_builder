import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/layout_result.dart';

void main() {
  const group = SlideRect(x: 40, y: 80, width: 400, height: 200);
  const picture = SlideRect(x: 90, y: 100, width: 100, height: 160);

  test('enlarging keeps the aspect and stays inside the image area', () {
    final next = scalePicture(picture, group, 1.15);
    expect(next.width / next.height, closeTo(picture.width / picture.height, 0.001));
    expect(next.x, greaterThanOrEqualTo(group.x));
    expect(next.y, greaterThanOrEqualTo(group.y));
    expect(next.x + next.width, lessThanOrEqualTo(group.x + group.width));
    expect(next.y + next.height, lessThanOrEqualTo(group.y + group.height));
    expect(next.width, greaterThan(picture.width));
  });

  test('shrinking keeps a visible picture', () {
    final next = scalePicture(picture, group, 0.2);
    expect(next.width, greaterThanOrEqualTo(group.width * 0.08 - 0.1));
    expect(next.width / next.height, closeTo(picture.width / picture.height, 0.001));
  });

  test('a fitted picture becomes a fraction of its row', () {
    final normalized = normalizePicture(picture, group);
    expect(normalized.x, closeTo(0.125, 0.001));
    expect(normalized.y, closeTo(0.1, 0.001));
    expect(normalized.width, closeTo(0.25, 0.001));
    expect(normalized.height, closeTo(0.8, 0.001));
  });

  test('moving stops at the edge of the image area', () {
    final next = movePicture(picture, group, -200, 80);
    expect(next.x, group.x);
    expect(next.y + next.height, group.y + group.height);
    expect(next.width, picture.width);
  });
}
