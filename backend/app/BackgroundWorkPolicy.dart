/// Shared Ubuntu data is read by local development, not rebuilt by every Mac run.
bool backgroundWorkersEnabled({required bool localSshDatabase, String? override}) {
  if (override == null || override.isEmpty) return !localSshDatabase;
  return switch (override.toLowerCase()) {
    '1' || 'true' => true,
    '0' || 'false' => false,
    _ => throw const FormatException('KOKO_BACKGROUND_WORKERSは0または1を指定してください。'),
  };
}
