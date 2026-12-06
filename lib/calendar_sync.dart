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
  });

  final String eventId;
  final String calendarId;
  final TaskCalendar calendar;
  final String title;
  final DateTime start;
  final DateTime end;
  final bool isAllDay;
}

class PublishResult {
  const PublishResult({
    required this.created,
    required this.updated,
    required this.skipped,
    required this.errors,
  });

  final int created;
  final int updated;
  final int skipped;
  final List<String> errors;
}

class CalendarSyncException implements Exception {
  const CalendarSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

List<CalendarDraftEvent> buildCalendarDrafts(DateTime date, DayPlan plan) {
  final dayStart = DateTime(date.year, date.month, date.day);
  final drafts = <CalendarDraftEvent>[];

  for (final block in plan.blocks) {
    if ((block.kind != ScheduleBlockKind.fixedClass &&
            block.kind != ScheduleBlockKind.focusSession) ||
        block.task == null) {
      continue;
    }
    final task = block.task!;
    drafts.add(
      CalendarDraftEvent(
        task: task,
        title: block.title,
        start: dayStart.add(Duration(minutes: block.startMinutes)),
        end: dayStart.add(Duration(minutes: block.endMinutes)),
        calendar: task.calendar,
        isUpdate: task.googleEventId != null,
      ),
    );
  }

  return drafts;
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

  Future<({String eventId, String calendarId, bool updated})> upsertEvent({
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
  Future<({String eventId, String calendarId, bool updated})> upsertEvent({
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
        );
      }
      if (patchResponse.statusCode != 404) {
        throw CalendarSyncException(
          'Failed to update "${draft.title}" (HTTP ${patchResponse.statusCode}).',
        );
      }
    } else if (existingEventId != null &&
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
    return (eventId: createdId, calendarId: targetCalendarId, updated: false);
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
          eventId: result.eventId,
          calendarId: result.calendarId,
        );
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
  );
}
