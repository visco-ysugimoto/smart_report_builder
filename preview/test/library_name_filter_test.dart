import 'package:flutter_test/flutter_test.dart';
import 'package:smart_report_preview/image_library.dart';

void main() {
  const source = LibrarySource(
    id: 'src',
    kind: LibrarySourceKind.folder,
    label: 'shots',
    origin: r'C:\shots',
    groups: [
      LibraryGroup(
        id: 'scratch',
        label: '傷',
        images: [
          LibraryImage(id: 'a', name: 'sample_傷.png', sourceId: 'src'),
          LibraryImage(id: 'b', name: 'overview.png', sourceId: 'src'),
        ],
      ),
      LibraryGroup(
        id: 'stain',
        label: '汚れ',
        images: [
          LibraryImage(id: 'c', name: '汚れ_01.jpg', sourceId: 'src'),
        ],
      ),
    ],
  );

  test('libraryImageIdsMatchingNameFilter returns all ids when filter is empty', () {
    expect(
      libraryImageIdsMatchingNameFilter([source], ''),
      {'a', 'b', 'c'},
    );
  });

  test('libraryImageIdsMatchingNameFilter matches case-insensitive substrings', () {
    expect(
      libraryImageIdsMatchingNameFilter([source], '傷'),
      {'a'},
    );
    expect(
      libraryImageIdsMatchingNameFilter([source], 'OVERVIEW'),
      {'b'},
    );
  });
}