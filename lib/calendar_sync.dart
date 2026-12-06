import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'day_planner.dart';
import 'task_store.dart';

const Map<TaskCalendar, String> allowedCalendarNames = {
  TaskCalendar.mainSchedule: 'Main Schedule',
  TaskCalendar.collegeMain: 'College | Main',
  TaskCalendar.collegeSides: 'College | Sides',
  TaskCalendar.research: 'Research',
};

class CalendarDraftEvent {
  const CalendarDraftEvent({
    required this.task,
    required this.title,
    required this.start,
    required this.end,
    required this.calendar,
    required this.isUpdate,
    this.selected = true,
  });

  final GridTask task;
  final String title;
  final DateTime start;
  final DateTime end;
  final TaskCalendar calendar;
  final bool isUpdate;
  final bool selected;

  CalendarDraftEvent copyWith({bool? selected}) {
    return CalendarDraftEvent(
      task: task,
      title: title,
      start: start,
      end: end,
      calendar: calendar,
      isUpdate: isUpdate,
      selected: selected ?? this.selected,
    );
  }
}

class CalendarSyncAccount {
  const CalendarSyncAccount({required this.email, this.displayName});

  final String email;
  final String? displayName;
}

class RemoteCalendar {
  const RemoteCalendar({required this.id, required this.summary});

  final String id;
  final String summary;
}

class RemoteCalendarEvent {
  const RemoteCalendarEvent({
    required this.eventId,
    required this.calendarId,
    required this.calendar,
    required this.title,
    required this.start,
    required this.end,
    this.isAllDay = false,
    this.updatedAt,
  });

  final String eventId;
  final String calendarId;
  final TaskCalendar calendar;
  final String title;
  final DateTime start;
  final DateTime end;
  final bool isAllDay;
  final DateTime? updatedAt;
}

class SyncReconciliationPlan {
  const SyncReconciliationPlan({
    required this.tasksToUpdateLocally,
    required this.tasksToUnlinkLocally,
    required this.inSyncTaskIds,
    required this.localNewerTaskIds,
  });

  final List<GridTask> tasksToUpdateLocally;
  final List<GridTask> tasksToUnlinkLocally;
  final Set<int> inSyncTaskIds;
  final Set<int> localNewerTaskIds;
}

class SyncPullSummary {
  const SyncPullSummary({
    required this.remoteEvents,
    required this.updatedLocallyCount,
    required this.unlinkedCount,
    required this.inSyncTaskIds,
    required this.matchingRemoteEventsById,
  });

  final List<RemoteCalendarEvent> remoteEvents;
  final int updatedLocallyCount;
  final int unlinkedCount;
  final Set<int> inSyncTaskIds;
  final Map<String, RemoteCalendarEvent> matchingRemoteEventsById;
}

class PublishResult {
  const PublishResult({
    required this.created,
    required this.updated,
    required this.skipped,
    required this.errors,
    this.succeededTaskIds = const {},
  });

  final int created;
  final int updated;
  final int skipped;
  final List<String> errors;
  final Set<int> succeededTaskIds;
}

class CalendarSyncException implements Exception {
  const CalendarSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

List<CalendarDraftEvent> buildCalendarDrafts(
  DateTime date,
  DayPlan plan, {
  Set<int> inSyncTaskIds = const {},
  Map<String, RemoteCalendarEvent> matchingRemoteEventsById = const {},
}) {
  final dayStart = DateTime(date.year, date.month, date.day);
  final drafts = <CalendarDraftEvent>[];

  for (final block in plan.blocks) {
    if ((block.kind != ScheduleBlockKind.fixedClass &&
            block.kind != ScheduleBlockKind.focusSession) ||
        block.task == null) {
      continue;
    }
    final task = block.task!;
    if (task.id != null && inSyncTaskIds.contains(task.id)) {
      continue;
    }
    final start = dayStart.add(Duration(minutes: block.startMinutes));
    final end = dayStart.add(Duration(minutes: block.endMinutes));
    final linkedRemote = task.googleEventId != null
        ? matchingRemoteEventsById[task.googleEventId!]
        : null;
    if (linkedRemote != null &&
        linkedRemote.title == block.title &&
        linkedRemote.start.isAtSameMomentAs(start) &&
        linkedRemote.end.isAtSameMomentAs(end) &&
        linkedRemote.calendar == task.calendar &&
        linkedRemote.calendarId == task.googleCalendarId) {
      continue;
    }
    drafts.add(
      CalendarDraftEvent(
        task: task,
        title: block.title,
        start: start,
        end: end,
        calendar: task.calendar,
        isUpdate: task.googleEventId != null,
      ),
    );
  }

  return drafts;
}

/// Reconciles locally linked tasks against fetched remote events using
/// newest-timestamp-wins semantics within `[windowStart, windowEnd)`.
SyncReconciliationPlan reconcileSyncedTasksWithRemote({
  required List<GridTask> localTasks,
  required List<RemoteCalendarEvent> remoteEvents,
  required DateTime windowStart,
  required DateTime windowEnd,
}) {
  final startDay = DateTime(
    windowStart.year,
    windowStart.month,
    windowStart.day,
  );
  final endDayBase = DateTime(windowEnd.year, windowEnd.month, windowEnd.day);
  final endHasTime =
      windowEnd.hour != 0 ||
      windowEnd.minute != 0 ||
      windowEnd.second != 0 ||
      windowEnd.millisecond != 0 ||
      windowEnd.microsecond != 0;
  final endDayExclusive = endHasTime
      ? endDayBase.add(const Duration(days: 1))
      : endDayBase;

  final remoteById = <String, RemoteCalendarEvent>{
    for (final event in remoteEvents)
      if (!event.isAllDay) event.eventId: event,
  };

  final tasksToUpdateLocally = <GridTask>[];
  final tasksToUnlinkLocally = <GridTask>[];
  final inSyncTaskIds = <int>{};
  final localNewerTaskIds = <int>{};

  for (final task in localTasks) {
    final taskId = task.id;
    final eventId = task.googleEventId;
    if (taskId == null || eventId == null) {
      continue;
    }

    final event = remoteById[eventId];
    if (event == null) {
      if (!task.date.isBefore(startDay) &&
          task.date.isBefore(endDayExclusive)) {
        tasksToUnlinkLocally.add(task);
      }
      continue;
    }

    final localStart = event.start.toLocal();
    final localEnd = event.end.toLocal();
    final remoteDate = DateTime(
      localStart.year,
      localStart.month,
      localStart.day,
    );
    final remoteStartMinutes = localStart.hour * 60 + localStart.minute;
    final rawDuration = localEnd.difference(localStart).inMinutes;
    final remoteDuration = rawDuration <= 0
        ? 60
        : rawDuration.clamp(1, 24 * 60);
    final trimmedTitle = event.title.trim();
    final remoteTitle = trimmedTitle.isEmpty
        ? '(Untitled event)'
        : trimmedTitle;

    final contentMatches =
        task.title == remoteTitle &&
        task.date == remoteDate &&
        task.kind == TaskKind.fixedClass &&
        task.startMinutes == remoteStartMinutes &&
        task.durationMinutes == remoteDuration &&
        task.calendar == event.calendar &&
        task.googleCalendarId == event.calendarId;

    if (contentMatches) {
      inSyncTaskIds.add(taskId);
      continue;
    }

    final localTs = task.updatedAt?.toUtc();
    final remoteTs = event.updatedAt?.toUtc();
    final remoteWins =
        remoteTs != null && (localTs == null || remoteTs.isAfter(localTs));

    if (remoteWins) {
      tasksToUpdateLocally.add(
        task.copyWith(
          title: remoteTitle,
          kind: TaskKind.fixedClass,
          date: remoteDate,
          startMinutes: remoteStartMinutes,
          durationMinutes: remoteDuration,
          calendar: event.calendar,
          googleCalendarId: event.calendarId,
          updatedAt: remoteTs,
        ),
      );
    } else {
      localNewerTaskIds.add(taskId);
    }
  }

  return SyncReconciliationPlan(
    tasksToUpdateLocally: tasksToUpdateLocally,
    tasksToUnlinkLocally: tasksToUnlinkLocally,
    inSyncTaskIds: inSyncTaskIds,
    localNewerTaskIds: localNewerTaskIds,
  );
}

List<ScheduleBlock> externalBlocksForDate(
  DateTime date,
  List<RemoteCalendarEvent> events,
) {
  final dayStart = DateTime(date.year, date.month, date.day);
  final dayEnd = dayStart.add(const Duration(days: 1));
  final blocks = <ScheduleBlock>[];

  for (final event in events) {
    if (event.isAllDay) continue;
    if (!event.end.isAfter(dayStart) || !event.start.isBefore(dayEnd)) {
      continue;
    }
    final startMinutes = event.start
        .difference(dayStart)
        .inMinutes
        .clamp(0, 1440);
    final endMinutes = event.end.difference(dayStart).inMinutes.clamp(0, 1440);
    if (endMinutes <= startMinutes) continue;
    blocks.add(
      ScheduleBlock(
        startMinutes: startMinutes,
        endMinutes: endMinutes,
        title: event.title,
        kind: ScheduleBlockKind.externalEvent,
        calendar: event.calendar,
        externalEventId: event.eventId,
      ),
    );
  }

  return blocks;
}

List<RemoteCalendarEvent> filterExternalCalendarEvents(
  List<RemoteCalendarEvent> remoteEvents,
  List<GridTask> localTasks,
) {
  final linkedEventIds = <String>{
    for (final task in localTasks)
      if (task.googleEventId != null) task.googleEventId!,
  };

  return [
    for (final event in remoteEvents)
      if (!event.isAllDay && !linkedEventIds.contains(event.eventId)) event,
  ];
}

String formatRfc3339Local(DateTime dt) {
  final year = dt.year.toString().padLeft(4, '0');
  final month = dt.month.toString().padLeft(2, '0');
  final day = dt.day.toString().padLeft(2, '0');
  final hour = dt.hour.toString().padLeft(2, '0');
  final minute = dt.minute.toString().padLeft(2, '0');
  final second = dt.second.toString().padLeft(2, '0');
  final datePart =
      '$year-$month-$day'
      'T$hour:$minute:$second';

  if (dt.isUtc) {
    return '${datePart}Z';
  }
  final offsetMinutes = dt.timeZoneOffset.inMinutes;
  if (offsetMinutes == 0) {
    return '${datePart}Z';
  }
  final sign = offsetMinutes < 0 ? '-' : '+';
  final absMinutes = offsetMinutes.abs();
  final offsetHours = (absMinutes ~/ 60).toString().padLeft(2, '0');
  final offsetMins = (absMinutes % 60).toString().padLeft(2, '0');
  return '$datePart$sign$offsetHours:$offsetMins';
}

Map<String, dynamic> buildGoogleEventPayload(CalendarDraftEvent draft) {
  return _buildEventPayloadMap(
    title: draft.title,
    start: draft.start,
    end: draft.end,
  );
}

Map<String, dynamic> _buildEventPayloadMap({
  required String title,
  required DateTime start,
  required DateTime end,
}) {
  return {
    'summary': title,
    'start': {'dateTime': formatRfc3339Local(start)},
    'end': {'dateTime': formatRfc3339Local(end)},
  };
}

abstract class CalendarSyncService {
  Future<CalendarSyncAccount?> currentAccount();

  Future<CalendarSyncAccount?> signIn();

  Future<void> signOut();

  Future<Map<TaskCalendar, RemoteCalendar>> fetchAllowedCalendars();

  Future<List<RemoteCalendarEvent>> fetchEventsForRange({
    required DateTime start,
    required DateTime end,
  });

  Future<
    ({String eventId, String calendarId, bool updated, DateTime updatedAt})
  >
  upsertEvent({
    required CalendarDraftEvent draft,
    required String targetCalendarId,
  });

  Future<void> deleteEvent({
    required String eventId,
    required String calendarId,
  });

  Future<RemoteCalendarEvent> updateExternalEvent({
    required RemoteCalendarEvent existing,
    required String title,
    required DateTime start,
    required DateTime end,
    required TaskCalendar targetCalendar,
  });
}

class GoogleCalendarSyncService implements CalendarSyncService {
  GoogleCalendarSyncService({
    GoogleSignIn? googleSignIn,
    http.Client? httpClient,
  }) : _injectedGoogleSignIn = googleSignIn,
       _injectedHttpClient = httpClient;

  static const _calendarScope = 'https://www.googleapis.com/auth/calendar';
  static const _baseApi = 'https://www.googleapis.com/calendar/v3';

  final GoogleSignIn? _injectedGoogleSignIn;
  final http.Client? _injectedHttpClient;
  GoogleSignIn? _lazyGoogleSignIn;
  http.Client? _lazyHttpClient;

  GoogleSignIn get _googleSignIn => _lazyGoogleSignIn ??=
      _injectedGoogleSignIn ?? GoogleSignIn(scopes: const [_calendarScope]);

  http.Client get _client =>
      _lazyHttpClient ??= _injectedHttpClient ?? http.Client();

  CalendarSyncAccount? _mapAccount(GoogleSignInAccount? account) {
    if (account == null) return null;
    return CalendarSyncAccount(
      email: account.email,
      displayName: account.displayName,
    );
  }

  @override
  Future<CalendarSyncAccount?> currentAccount() async {
    final existing = _googleSignIn.currentUser;
    if (existing != null) {
      return _mapAccount(existing);
    }
    try {
      final silent = await _googleSignIn.signInSilently();
      return _mapAccount(silent);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CalendarSyncAccount?> signIn() async {
    final account = await _googleSignIn.signIn();
    return _mapAccount(account);
  }

  @override
  Future<void> signOut() async {
    await _googleSignIn.signOut();
  }

  DateTime? _parseUpdatedAt(dynamic raw) {
    if (raw is! String || raw.isEmpty) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  DateTime _parseUpdatedAtOrNow(Map<String, dynamic> data) {
    return _parseUpdatedAt(data['updated']) ?? DateTime.now().toUtc();
  }

  Future<Map<String, String>> _authHeaders() async {
    var account = _googleSignIn.currentUser;
    account ??= await _googleSignIn.signInSilently();
    if (account == null) {
      throw const CalendarSyncException(
        'Not signed in to Google. Connect your Google account first.',
      );
    }
    final headers = await account.authHeaders;
    return {...headers, 'Content-Type': 'application/json'};
  }

  @override
  Future<Map<TaskCalendar, RemoteCalendar>> fetchAllowedCalendars() async {
    final headers = await _authHeaders();
    final matched = <TaskCalendar, RemoteCalendar>{};
    final expectedByNormalizedName = {
      for (final entry in allowedCalendarNames.entries)
        entry.value.trim().toLowerCase(): entry.key,
    };

    String? pageToken;
    do {
      final query = <String, String>{'pageToken': ?pageToken};
      final uri = Uri.parse('$_baseApi/users/me/calendarList')
          .replace(queryParameters: query.isEmpty ? null : query);
      final response = await _client.get(uri, headers: headers);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CalendarSyncException(
          'Failed to list Google Calendars (HTTP ${response.statusCode}).',
        );
      }
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final items = (body['items'] as List<dynamic>? ?? const []);
      for (final raw in items) {
        final item = raw as Map<String, dynamic>;
        final id = item['id'] as String?;
        final summary = item['summary'] as String?;
        if (id == null || summary == null) continue;
        final key = expectedByNormalizedName[summary.trim().toLowerCase()];
        if (key != null && !matched.containsKey(key)) {
          matched[key] = RemoteCalendar(id: id, summary: summary);
        }
      }
      pageToken = body['nextPageToken'] as String?;
    } while (pageToken != null && pageToken.isNotEmpty);

    return matched;
  }

  @override
  Future<List<RemoteCalendarEvent>> fetchEventsForRange({
    required DateTime start,
    required DateTime end,
  }) async {
    final headers = await _authHeaders();
    final calendars = await fetchAllowedCalendars();
    final timeMin = formatRfc3339Local(start);
    final timeMax = formatRfc3339Local(end);
    final events = <RemoteCalendarEvent>[];

    for (final entry in calendars.entries) {
      final calendar = entry.key;
      final remoteCal = entry.value;
      final encodedCalId = Uri.encodeComponent(remoteCal.id);

      String? pageToken;
      do {
        final uri = Uri.parse('$_baseApi/calendars/$encodedCalId/events')
            .replace(
              queryParameters: <String, String>{
                'timeMin': timeMin,
                'timeMax': timeMax,
                'singleEvents': 'true',
                'orderBy': 'startTime',
                'pageToken': ?pageToken,
              },
            );
        final response = await _client.get(uri, headers: headers);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw CalendarSyncException(
            'Failed to load events for "${remoteCal.summary}" (HTTP ${response.statusCode}).',
          );
        }
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final items = (body['items'] as List<dynamic>? ?? const []);
        for (final raw in items) {
          final item = raw as Map<String, dynamic>;
          if (item['status'] == 'cancelled') continue;
          final eventId = item['id'] as String?;
          if (eventId == null || eventId.isEmpty) continue;

          final rawTitle = (item['summary'] as String?)?.trim() ?? '';
          final title = rawTitle.isEmpty ? '(Untitled event)' : rawTitle;
          final startMap = item['start'] as Map<String, dynamic>?;
          final endMap = item['end'] as Map<String, dynamic>?;
          if (startMap == null || endMap == null) continue;

          final startDateTime = startMap['dateTime'] as String?;
          final endDateTime = endMap['dateTime'] as String?;
          final startDate = startMap['date'] as String?;
          final endDate = endMap['date'] as String?;
          final updatedAt = _parseUpdatedAt(item['updated']);

          if (startDateTime != null && endDateTime != null) {
            events.add(
              RemoteCalendarEvent(
                eventId: eventId,
                calendarId: remoteCal.id,
                calendar: calendar,
                title: title,
                start: DateTime.parse(startDateTime).toLocal(),
                end: DateTime.parse(endDateTime).toLocal(),
                isAllDay: false,
                updatedAt: updatedAt,
              ),
            );
          } else if (startDate != null && endDate != null) {
            events.add(
              RemoteCalendarEvent(
                eventId: eventId,
                calendarId: remoteCal.id,
                calendar: calendar,
                title: title,
                start: DateTime.parse(startDate),
                end: DateTime.parse(endDate),
                isAllDay: true,
                updatedAt: updatedAt,
              ),
            );
          }
        }
        pageToken = body['nextPageToken'] as String?;
      } while (pageToken != null && pageToken.isNotEmpty);
    }

    events.sort((a, b) => a.start.compareTo(b.start));
    return events;
  }

  @override
  Future<
    ({String eventId, String calendarId, bool updated, DateTime updatedAt})
  >
  upsertEvent({
    required CalendarDraftEvent draft,
    required String targetCalendarId,
  }) async {
    final headers = await _authHeaders();
    final payload = jsonEncode(buildGoogleEventPayload(draft));
    final encodedCalendarId = Uri.encodeComponent(targetCalendarId);
    final existingEventId = draft.task.googleEventId;
    final existingCalendarId = draft.task.googleCalendarId;

    if (existingEventId != null && existingCalendarId == targetCalendarId) {
      final patchUri = Uri.parse(
        '$_baseApi/calendars/$encodedCalendarId/events/${Uri.encodeComponent(existingEventId)}',
      );
      final patchResponse = await _client.patch(
        patchUri,
        headers: headers,
        body: payload,
      );
      if (patchResponse.statusCode >= 200 && patchResponse.statusCode < 300) {
        final data = jsonDecode(patchResponse.body) as Map<String, dynamic>;
        return (
          eventId: (data['id'] as String?) ?? existingEventId,
          calendarId: targetCalendarId,
          updated: true,
          updatedAt: _parseUpdatedAtOrNow(data),
        );
      }
      if (patchResponse.statusCode != 404 && patchResponse.statusCode != 410) {
        throw CalendarSyncException(
          'Failed to update "${draft.title}" (HTTP ${patchResponse.statusCode}).',
        );
      }
    }

    final postUri = Uri.parse('$_baseApi/calendars/$encodedCalendarId/events');
    final postResponse = await _client.post(
      postUri,
      headers: headers,
      body: payload,
    );
    if (postResponse.statusCode < 200 || postResponse.statusCode >= 300) {
      throw CalendarSyncException(
        'Failed to publish "${draft.title}" (HTTP ${postResponse.statusCode}).',
      );
    }
    final data = jsonDecode(postResponse.body) as Map<String, dynamic>;
    final createdId = data['id'] as String?;
    if (createdId == null || createdId.isEmpty) {
      throw CalendarSyncException(
        'Google Calendar did not return an event id for "${draft.title}".',
      );
    }
    if (existingEventId != null &&
        existingCalendarId != null &&
        existingCalendarId != targetCalendarId) {
      final oldDeleteUri = Uri.parse(
        '$_baseApi/calendars/${Uri.encodeComponent(existingCalendarId)}/events/${Uri.encodeComponent(existingEventId)}',
      );
      try {
        await _client.delete(oldDeleteUri, headers: headers);
      } catch (_) {
        // Best-effort cleanup when a task moved between calendars.
      }
    }
    return (
      eventId: createdId,
      calendarId: targetCalendarId,
      updated: false,
      updatedAt: _parseUpdatedAtOrNow(data),
    );
  }

  @override
  Future<void> deleteEvent({
    required String eventId,
    required String calendarId,
  }) async {
    final headers = await _authHeaders();
    final deleteUri = Uri.parse(
      '$_baseApi/calendars/${Uri.encodeComponent(calendarId)}/events/${Uri.encodeComponent(eventId)}',
    );
    final response = await _client.delete(deleteUri, headers: headers);
    if (response.statusCode == 404 || response.statusCode == 410) {
      return;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CalendarSyncException(
        'Failed to delete Google Calendar event (HTTP ${response.statusCode}).',
      );
    }
  }

  @override
  Future<RemoteCalendarEvent> updateExternalEvent({
    required RemoteCalendarEvent existing,
    required String title,
    required DateTime start,
    required DateTime end,
    required TaskCalendar targetCalendar,
  }) async {
    final trimmedTitle = title.trim();
    if (trimmedTitle.isEmpty) {
      throw const CalendarSyncException('Event title must not be empty.');
    }
    final headers = await _authHeaders();
    final calendars = await fetchAllowedCalendars();
    final target = calendars[targetCalendar];
    if (target == null) {
      final expectedName = allowedCalendarNames[targetCalendar];
      throw CalendarSyncException(
        'Calendar "$expectedName" not found in your Google Calendar.',
      );
    }

    final payload = jsonEncode(
      _buildEventPayloadMap(title: trimmedTitle, start: start, end: end),
    );
    final encodedTargetCalId = Uri.encodeComponent(target.id);

    if (target.id == existing.calendarId) {
      final patchUri = Uri.parse(
        '$_baseApi/calendars/$encodedTargetCalId/events/${Uri.encodeComponent(existing.eventId)}',
      );
      final response = await _client.patch(
        patchUri,
        headers: headers,
        body: payload,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw CalendarSyncException(
          'Failed to update "$trimmedTitle" (HTTP ${response.statusCode}).',
        );
      }
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      return RemoteCalendarEvent(
        eventId: (data['id'] as String?) ?? existing.eventId,
        calendarId: target.id,
        calendar: targetCalendar,
        title: trimmedTitle,
        start: start,
        end: end,
        updatedAt: _parseUpdatedAtOrNow(data),
      );
    }

    final postUri = Uri.parse('$_baseApi/calendars/$encodedTargetCalId/events');
    final postResponse = await _client.post(
      postUri,
      headers: headers,
      body: payload,
    );
    if (postResponse.statusCode < 200 || postResponse.statusCode >= 300) {
      throw CalendarSyncException(
        'Failed to move "$trimmedTitle" (HTTP ${postResponse.statusCode}).',
      );
    }
    final data = jsonDecode(postResponse.body) as Map<String, dynamic>;
    final createdId = data['id'] as String?;
    if (createdId == null || createdId.isEmpty) {
      throw CalendarSyncException(
        'Google Calendar did not return an event id for "$trimmedTitle".',
      );
    }
    try {
      await _client.delete(
        Uri.parse(
          '$_baseApi/calendars/${Uri.encodeComponent(existing.calendarId)}/events/${Uri.encodeComponent(existing.eventId)}',
        ),
        headers: headers,
      );
    } catch (_) {
      // Best-effort cleanup when moving across calendars.
    }
    return RemoteCalendarEvent(
      eventId: createdId,
      calendarId: target.id,
      calendar: targetCalendar,
      title: trimmedTitle,
      start: start,
      end: end,
      updatedAt: _parseUpdatedAtOrNow(data),
    );
  }
}

Future<PublishResult> publishCalendarDrafts({
  required List<CalendarDraftEvent> drafts,
  required CalendarSyncService service,
  required TaskStore store,
}) async {
  final selected = drafts.where((d) => d.selected).toList();
  final skipped = drafts.length - selected.length;
  if (selected.isEmpty) {
    return PublishResult(
      created: 0,
      updated: 0,
      skipped: skipped,
      errors: const [],
    );
  }

  final calendars = await service.fetchAllowedCalendars();
  var created = 0;
  var updated = 0;
  final errors = <String>[];
  final succeededTaskIds = <int>{};

  for (final draft in selected) {
    final target = calendars[draft.calendar];
    if (target == null) {
      final expectedName = allowedCalendarNames[draft.calendar];
      errors.add('Calendar "$expectedName" not found in your Google Calendar.');
      continue;
    }

    try {
      final result = await service.upsertEvent(
        draft: draft,
        targetCalendarId: target.id,
      );
      if (draft.task.id != null) {
        await store.setCalendarSyncLink(
          draft.task.id!,
          googleEventId: result.eventId,
          googleCalendarId: result.calendarId,
          updatedAt: result.updatedAt,
        );
        succeededTaskIds.add(draft.task.id!);
      }
      if (result.updated) {
        updated++;
      } else {
        created++;
      }
    } catch (error) {
      errors.add(error.toString());
    }
  }

  return PublishResult(
    created: created,
    updated: updated,
    skipped: skipped,
    errors: errors,
    succeededTaskIds: succeededTaskIds,
  );
}

Future<SyncPullSummary> pullAndReconcileCalendar({
  required CalendarSyncService service,
  required TaskStore store,
  required DateTime windowStart,
  required DateTime windowEnd,
}) async {
  final remoteEvents = await service.fetchEventsForRange(
    start: windowStart,
    end: windowEnd,
  );
  final localTasks = await store.loadAll();
  final plan = reconcileSyncedTasksWithRemote(
    localTasks: localTasks,
    remoteEvents: remoteEvents,
    windowStart: windowStart,
    windowEnd: windowEnd,
  );

  for (final updatedTask in plan.tasksToUpdateLocally) {
    await store.update(updatedTask, updatedAt: updatedTask.updatedAt);
  }
  for (final unlinkedTask in plan.tasksToUnlinkLocally) {
    final taskId = unlinkedTask.id;
    if (taskId != null) {
      await store.setCalendarSyncLink(
        taskId,
        googleEventId: null,
        googleCalendarId: null,
      );
    }
  }

  final inSyncTaskIds = <int>{
    ...plan.inSyncTaskIds,
    for (final task in plan.tasksToUpdateLocally)
      if (task.id != null) task.id!,
  };
  final matchingRemoteEventsById = <String, RemoteCalendarEvent>{
    for (final event in remoteEvents)
      if (!event.isAllDay) event.eventId: event,
  };

  return SyncPullSummary(
    remoteEvents: remoteEvents,
    updatedLocallyCount: plan.tasksToUpdateLocally.length,
    unlinkedCount: plan.tasksToUnlinkLocally.length,
    inSyncTaskIds: inSyncTaskIds,
    matchingRemoteEventsById: matchingRemoteEventsById,
  );
}
