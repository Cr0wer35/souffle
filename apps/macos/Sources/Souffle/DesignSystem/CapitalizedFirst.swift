extension String {
    /// Une date française en tête de ligne : « Mercredi 10 décembre ».
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
