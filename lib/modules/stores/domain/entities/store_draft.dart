/// Dados do formulário de loja (B29), antes de validar e salvar. Dart puro.
class StoreDraft {
  const StoreDraft({
    required this.name,
    this.code,
    this.address,
    this.city,
    this.latitude,
    this.longitude,
  });

  final String name;
  final String? code;
  final String? address;
  final String? city;
  final double? latitude;
  final double? longitude;

  /// Sem espaços nas pontas e com texto vazio virando `null`, como o banco
  /// guarda.
  StoreDraft normalized() => StoreDraft(
    name: name.trim(),
    code: _clean(code),
    address: _clean(address),
    city: _clean(city),
    latitude: latitude,
    longitude: longitude,
  );

  static String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
