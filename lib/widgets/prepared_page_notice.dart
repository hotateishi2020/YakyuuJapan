import 'package:flutter/material.dart';

class PreparedPageNotice extends StatelessWidget {
  const PreparedPageNotice({super.key, required this.onRetry, this.message});
  final VoidCallback onRetry;
  final String? message;
  @override
  Widget build(BuildContext context) => Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
    Text(message ?? '表示データを準備中です。少し待って再読み込みしてください。'),
    TextButton(onPressed: onRetry, child: const Text('再読み込み')),
  ]));
}
