# Configuration d'OpenBao pour le labo (action A-44, constat C-45).
storage "raft" {
  path    = "/openbao/file"   # les secrets sont rangés ici, chiffrés
  node_id = "labo"
}
listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = true   # labo uniquement : le port n'est ouvert que sur 127.0.0.1
}
api_addr      = "http://127.0.0.1:8200"
cluster_addr  = "http://127.0.0.1:8201"
disable_mlock = true
ui            = true

# Journal d'audit : une ligne pour chaque demande faite au coffre (traçabilité)
audit "file" "journal" {
  description = "Journal des accès aux secrets du labo"
  options {
    file_path = "/openbao/logs/audit.log"
  }
}
