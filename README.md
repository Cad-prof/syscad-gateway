# syscad-gateway

API gateway de SysCad, en Nginx. Un seul point d'entrée (`http://localhost:8000/api/v1/...`) devant
`syscad-traitement` (port 8080) et `syscad-dossiers` (port 8081).

Conception, décisions et parcours d'apprentissage : [`docs/gateway-nginx.md`](docs/gateway-nginx.md).

## Démarrage en cinq commandes

```bash
cp .env.example .env
docker compose -f docker-compose.yml -f docker-compose.mock.yml up -d  # gateway + faux services
bash scripts/smoke-test.sh mock                                        # routage et garde-fous
docker compose logs -f gateway                                         # journal d'accès JSON
```

Le smoke `mock` vérifie uniquement le routage et les en-têtes; il ne valide pas de jetons. Pour le smoke réel, initialiser les bases et Keycloak avec le [guide local](docs/demarrage-local-conteneurs.md), puis fournir des access tokens valides dans `SYSCAD_TOKEN_ADMIN`, `SYSCAD_TOKEN_AGENT` et `SYSCAD_TOKEN_UTILISATEUR`.

```bash
docker compose --profile auth -f docker-compose.yml -f docker-compose.local.yml up -d --build
bash scripts/smoke-test.sh real
```

## Pile complète avec les services dans Docker

Pour exécuter aussi `syscad-traitement` et `syscad-dossiers` en conteneurs (tout en gardant PostgreSQL/PostGIS natif), suivre le [guide de démarrage local conteneurisé](docs/demarrage-local-conteneurs.md). Cette configuration utilise `docker-compose.local.yml` en complément du Compose de la gateway.

Les bases `syscad`, `syscad_dossiers` et `syscad_keycloak` sont créées sur le PostgreSQL natif. `.\scripts\bootstrap-keycloak.ps1` configure les secrets locaux, le realm et le compte de service Dossiers → Traitement. Les `.env` sont ignorés par Git; aucun secret n'est affiché.

Pour employer exceptionnellement un conteneur de base, activer le profil `container-db` dans le
dépôt du service et régler son `DB_URL` vers le port exposé (5433 pour Traitement, 5434 pour Dossiers).

## Appeler l'API par la gateway

```bash
curl -H "Authorization: Bearer <access-token-Keycloak>" "http://localhost:8000/api/v1/parcelles?commune=Commune%20Test%20A"
curl http://localhost:8000/gateway/health          # santé de la gateway
curl http://localhost:8000/gateway/health/traitement
curl http://localhost:8000/docs/dossiers.json      # contrat OpenAPI
```

## Contenu

| Chemin | Rôle |
| --- | --- |
| `nginx/nginx.conf` | Réglages généraux et ordre de chargement |
| `nginx/templates/` | Upstreams, rendus au démarrage depuis les variables d'environnement |
| `keycloak/realm/syscad-realm.json` | Realm, clients OIDC, audience API et rôles |
| `nginx/gateway/10-maps.conf` | Identifiant de requête, CORS |
| `nginx/gateway/20-logging.conf`, `30-limits.conf` | Journal JSON, limitation de débit |
| `nginx/gateway/40-server.conf` | Routage et réglages par route |
| `nginx/gateway/errors.inc` | Erreurs de la gateway en `problem+json` |
| `nginx/snippets/` | Blocs réutilisés par les routes |
| `scripts/` | Bootstrap PostgreSQL/Keycloak, tests de fumée et faux services |

Commandes utiles : `docker compose exec gateway nginx -t` (valider), `docker compose exec gateway nginx -T`
(afficher la configuration finale assemblée), `docker compose exec gateway nginx -s reload` (recharger sans coupure).
