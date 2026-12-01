enum TechnicianFailureType { network, server, unexpected }

/// A lista de técnicos vem do Supabase (profiles e store_assignments não são
/// espelhados no Drift), então só existe com internet.
class TechnicianFailure implements Exception {
  const TechnicianFailure(this.type);

  final TechnicianFailureType type;

  @override
  String toString() => 'TechnicianFailure: ${type.name}';
}
