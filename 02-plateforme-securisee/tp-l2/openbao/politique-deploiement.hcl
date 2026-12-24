# Le script de démarrage peut LIRE les secrets du labo, sans pouvoir les modifier.
path "culinova/data/*" {
  capabilities = ["read"]
}
