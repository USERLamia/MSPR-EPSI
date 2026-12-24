# Grafana ne peut lire QUE son propre secret (principe de C-13 : chacun ses secrets).
path "culinova/data/grafana-lecture" {
  capabilities = ["read"]
}
