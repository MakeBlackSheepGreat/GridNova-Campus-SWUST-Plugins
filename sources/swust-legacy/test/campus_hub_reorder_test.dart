import 'package:flutter_test/flutter_test.dart';
import 'package:gridnova_campus/ui/campus_hub_page.dart';

void main() {
  test('onReorderItem 新契约：向下、向上与原地重排保持唯一项且不重复扣减索引', () {
    const source = ['calendar', 'timetable', 'exams', 'services'];
    expect(reorderCampusEntryIds(source, 0, 2), [
      'timetable',
      'exams',
      'calendar',
      'services',
    ]);
    expect(reorderCampusEntryIds(source, 3, 0), [
      'services',
      'calendar',
      'timetable',
      'exams',
    ]);
    expect(reorderCampusEntryIds(source, 1, 1), source);
    expect(source, ['calendar', 'timetable', 'exams', 'services']);
  });
}
