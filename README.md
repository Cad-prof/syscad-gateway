# syscad-gateway

API gateway de SysCad, en Nginx. Un seul point d'entrée (`http://localhost:8000/api/v1/...`) devant
`syscad-traitement` (port 8080) et `syscad-dossiers` (port 8081).

Conception, décisions et parcours d'apprentissage : [`docs/gateway-nginx.md`](docs/gateway-nginx.md).

## Démarrage en cinq commandes

```bash
cp .env.example .env
cp nginx/gateway/identities.map.example nginx/gateway/identities.map   # jetons de développement
docker compose -f docker-compose.yml -f docker-compose.mock.yml up -d  # gateway + faux services
bash scripts/smoke-test.sh mock                                        # 51 vérifications
docker compose logs -f gateway                                         # journal d'accès JSON
```

Avec les vrais services (lancés sur 8080 et 8081, base de données comprise) :

```bash
docker compose up -d
bash scripts/smoke-test.sh real
```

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
