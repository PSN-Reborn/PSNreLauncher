import 'package:flutter/material.dart';

import 'services/download_queue.dart';

class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key, required this.queue});

  final DownloadQueue queue;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<DownloadTask>>(
      stream: queue.changes,
      initialData: queue.tasks,
      builder: (context, snapshot) {
        final tasks = snapshot.data ?? [];
        return ListView(
          padding: const EdgeInsets.all(40),
          children: [
            Text('Downloads', style: Theme.of(context).textTheme.displaySmall),
            const SizedBox(height: 24),
            if (queue.historyError != null) SelectableText(queue.historyError!),
            if (tasks.isEmpty) const Text('No downloads yet.'),
            for (final task in tasks)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(task.uri.pathSegments.last),
                      Text(task.state.name),
                      if (task.state == DownloadState.downloading) ...[
                        LinearProgressIndicator(value: task.progress?.fraction),
                        if (task.progress != null)
                          Text(
                            '${task.progress!.received} / '
                            '${task.progress!.total > 0 ? task.progress!.total : "unknown"} bytes · '
                            '${task.progress!.speed} bytes/s · '
                            'ETA ${task.progress!.remaining?.inSeconds ?? "unknown"} s',
                          ),
                      ],
                      if (task.error != null) Text('${task.error}'),
                      if (task.state == DownloadState.queued ||
                          task.state == DownloadState.downloading)
                        TextButton(
                          onPressed: () => queue.cancel(task.id),
                          child: const Text('Cancel'),
                        ),
                      if (task.state == DownloadState.cancelled ||
                          task.state == DownloadState.failed)
                        TextButton(
                          onPressed: () => queue.retry(task.id),
                          child: const Text('Retry download'),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
