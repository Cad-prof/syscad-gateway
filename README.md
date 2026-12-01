# syscad-gateway

API gateway de SysCad, en Nginx. Un seul point d'entrée (`http://localhost:8000/api/v1/...`) devant
`syscad-traitement` (port 8080) et `syscad-dossiers` (port 8081).

Conception, décisions et parcours d'apprentissage : [`docs/gateway-nginx.md`](docs/gateway-nginx.md).

## Démarrage en cinq commandes

```bash
cp .env.example .env
cp nginx/gateway/identities.map.example nginx/gateway/identities.map   # jetons de développement
docker compose -f docker-compose.yml -f docker-compose.mock.yml up -d  # gateway + faux services
bash scripts/smoke-test.sh mock                                        # routage et garde-fous
docker compose logs -f gateway                                         # journal d'accès JSON
```

Avec les vrais services (lancés sur 8080 et 8081, connectés au PostgreSQL natif sur 5432) :

```bash
docker compose up -d
bash scripts/smoke-test.sh real
```

## Pile complète avec les services dans Docker

Pour exécuter aussi `syscad-traitement` et `syscad-dossiers` en conteneurs (tout en gardant PostgreSQL/PostGIS natif), suivre le [guide de démarrage local conteneurisé](docs/demarrage-local-conteneurs.md). Cette configuration utilise `docker-compose.local.yml` en complément du Compose de la gateway.

Les bases `syscad` et `syscad_dossiers` sont initialisées une seule fois depuis PowerShell :
`.\scripts\bootstrap-local-postgres.ps1`. Le script demande le mot de passe superutilisateur
PostgreSQL et récupère les mots de passe applicatifs dans les fichiers `.env` des deux services.
Les conteneurs de base de données ne sont plus démarrés par défaut.

Pour employer exceptionnellement un conteneur de base, activer le profil `container-db` dans le
dépôt du service et régler son `DB_URL` vers le port exposé (5433 pour Traitement, 5434 pour Dossiers).

## Appeler l'API par la gateway

Plus d'en-têtes `X-User-Id` / `X-User-Role` à la main : on présente un jeton, la gateway injecte l'identité.

| Jeton (développement) | Utilisateur | Rôle |
| --- | --- | --- |
| `dev-admin` | `u-admin` | `ADMIN` |
| `dev-agent` | `u-agent` | `AGENT_CONTROLE` |
| `dev-autorite` | `u-autorite` | `AUTORITE_VALIDATION` |
| `dev-gestionnaire` | `u-gestionnaire` | `GESTIONNAIRE_DOSSIERS` |
| `dev-utilisateur1`, `dev-utilisateur2` | `u-util1`, `u-util2` | `UTILISATEUR_AUTORISE` |

```bash
curl -H "Authorization: Bearer dev-admin" "http://localhost:8000/api/v1/parcelles?commune=Commune%20Test%20A"
curl -H "Authorization: Bearer dev-gestionnaire" http://localhost:8000/api/v1/parcelles/<id>/dossier
curl http://localhost:8000/gateway/health          # santé de la gateway
curl http://localhost:8000/gateway/health/traitement
curl http://localhost:8000/docs/dossiers.json      # contrat OpenAPI
```

## Contenu

| Chemin | Rôle |
| --- | --- |
| `nginx/nginx.conf` | Réglages généraux et ordre de chargement |
| `nginx/templates/` | Upstreams, rendus au démarrage depuis les variables d'environnement |
| `nginx/gateway/10-maps.conf` | Identité, identifiant de requête, CORS |
| `nginx/gateway/20-logging.conf`, `30-limits.conf` | Journal JSON, limitation de débit |
| `nginx/gateway/40-server.conf` | Routage et réglages par route |
| `nginx/gateway/errors.inc` | Erreurs de la gateway en `problem+json` |
| `nginx/gateway/identities.map` | Jetons -> identité (hors Git) |
| `nginx/snippets/` | Blocs réutilisés par les routes |
| `scripts/` | Tests de fumée et faux services |

Commandes utiles : `docker compose exec gateway nginx -t` (valider), `docker compose exec gateway nginx -T`
(afficher la configuration finale assemblée), `docker compose exec gateway nginx -s reload` (recharger sans coupure).
