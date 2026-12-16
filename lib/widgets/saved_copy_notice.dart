import 'package:flutter/material.dart';

import '../services/saved_copy.dart';

/// Says that [page] is a copy kept on this device and when it was read from the server;
/// nothing for a page that has just come from the server.
class SavedCopyNotice extends StatelessWidget {
  const SavedCopyNotice(this.page, {super.key});
  final Map? page;

  static String _two(int part) => part.toString().padLeft(2, '0');

  static String time(DateTime at) =>
      '${at.year}/${_two(at.month)}/${_two(at.day)} ${_two(at.hour)}:${_two(at.minute)}';

  @override
  Widget build(BuildContext context) {
    final at = SavedCopy.savedAt(page);
    if (at == null) return const SizedBox.shrink();
    return Card(
      key: const Key('saved-copy-notice'),
      color: Colors.orange.shade50,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.cloud_off, color: Colors.orange.shade900),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'تعذر الوصول إلى الخادم: نسخة محفوظة بتاريخ ${time(at)}، ولا تشمل ما سُجّل بعدها.'
                '${page?[SavedCopy.otherPeriodKey] == true ? ' الفترة المطلوبة غير محفوظة، فهذه آخر فترة فُتحت.' : ''}',
                style: TextStyle(color: Colors.orange.shade900),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
