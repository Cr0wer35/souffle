/// Signature des événements clavier que Souffle poste lui-même (champ `eventSourceUserData` d'un `CGEvent`).
/// Les règles qui observent le clavier s'en servent pour ignorer les touches de Souffle (son Cmd+V, un Tab rejoué).
public enum SyntheticEvent {
    /// Collage, copie, Tab rejoué : jamais une frappe de l'utilisateur.
    public static let marker: Int64 = 0x534F_5546 // « SOUF »
    /// Touches postées par la sonde de test de la correction en direct : traitées comme celles de l'utilisateur.
    public static let probeMarker: Int64 = 0x534F_5550 // « SOUP »
}
