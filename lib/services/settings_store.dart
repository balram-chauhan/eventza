import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/reminder_lead.dart';

const defaultEventTemplate = '{event_name}, {date}, {time}, {venue}';

/// The default before dates were added to messages; saved copies are upgraded.
const _oldDefaultTemplate = '{event_name}, {time}, {venue}';
const defaultGeminiModel = 'gemini-flash-latest';

class AppSettings {
  const AppSettings({
    this.cadence = ReminderLead.morningOf,
    this.morningHour = 8,
    this.eveningHour = 20,
    this.template = defaultEventTemplate,
    this.model = defaultGeminiModel,
  });

  final ReminderLead cadence;
  final int morningHour;
  final int eveningHour;
  final String template;
  final String model;

  AppSettings copyWith({
    ReminderLead? cadence,
    int? morningHour,
    int? eveningHour,
    String? template,
    String? model,
  }) => AppSettings(
    cadence: cadence ?? this.cadence,
    morningHour: morningHour ?? this.morningHour,
    eveningHour: eveningHour ?? this.eveningHour,
    template: template ?? this.template,
    model: model ?? this.model,
  );
}

class SettingsStore {
  static const _secure = FlutterSecureStorage();
  static const _keyApi = 'gemini_api_key';

  Future<AppSettings> load() async {
    final p = await SharedPreferences.getInstance();
    return AppSettings(
      cadence: ReminderLead.fromName(p.getString('cadence')),
      morningHour: p.getInt('morningHour') ?? 8,
      eveningHour: p.getInt('eveningHour') ?? 20,
      template: _template(p.getString('template')),
      model: p.getString('model') ?? defaultGeminiModel,
    );
  }

  static String _template(String? saved) =>
      (saved == null || saved == _oldDefaultTemplate)
      ? defaultEventTemplate
      : saved;

  Future<void> save(AppSettings s) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('cadence', s.cadence.name);
    await p.setInt('morningHour', s.morningHour);
    await p.setInt('eveningHour', s.eveningHour);
    await p.setString('template', s.template);
    await p.setString('model', s.model);
  }

  Future<String?> apiKey() => _secure.read(key: _keyApi);

  Future<void> saveApiKey(String key) => key.trim().isEmpty
      ? _secure.delete(key: _keyApi)
      : _secure.write(key: _keyApi, value: key.trim());
}
