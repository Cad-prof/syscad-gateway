# API Gateway SysCad avec Nginx : conception, configuration et apprentissage

Projet SysCad · Version 0.1 · 19 novembre 2026 · Statut : proposition à valider
Complète les sections « Intégration à l'API Gateway » des spécifications de `syscad-traitement` (section 10) et de `syscad-dossiers` (section 11).

## 1. Rôle de la gateway

La gateway est le **seul point d'entrée** du système. Les clients (futur frontend, `curl`) ne connaissent qu'une adresse ; elle répartit les requêtes entre les deux microservices sans changer les chemins `/api/v1/...`.

| La gateway fait | La gateway ne fait pas |
| --- | --- |
| Authentifier (jeton -> identité) et injecter `X-User-Id`, `X-User-Role`, `X-Request-Id` | Décider des droits : la matrice rôle/action reste dans les services |
| Router par chemin vers le bon service | Connaître le métier (états, validations, règles cadastrales) |
| Refuser tôt : méthode, chemin ambigu, taille, débit | Modifier le corps des requêtes ou des réponses |
| Journaliser chaque requête (JSON, identifiant de requête) | Mettre en cache des données personnelles |
| Produire des erreurs `problem+json` quand un service est absent | Remplacer les erreurs des services : elles passent telles quelles |

Pourquoi ne pas déplacer les droits dans la gateway ? Les services doivent rester sûrs même appelés autrement (tests, appel de service à service). Une règle de droits écrite à deux endroits finit par diverger.

## 2. Architecture

```mermaid
flowchart LR
    C["Client"] -->|"HTTP + Authorization: Bearer"| G["Gateway Nginx :8000"]
    G -->|"/api/v1/parcelles/*/dossier, /demandes"| D["syscad-dossiers :8081"]
    G -->|"/api/v1/parcelles, /imports, /couches, /exports"| T["syscad-traitement :8080"]
    D -->|"fiche, recherche (appel direct, identité de service)"| T
    D --> DB1[("PostgreSQL dossiers")]
    T --> DB2[("PostgreSQL / PostGIS")]
```

Le flux interne d'une requête (chaque étape est une **phase** de Nginx, voir section 6) :

1. `rewrite` : garde-fous (chemin ambigu, méthode), pré-vol CORS. Un `return` ici termine tout.
2. Choix de la `location` (routage).
3. `preaccess` : limitation de débit.
4. `access` : sous-requête interne `/_auth` (le jeton est-il connu ?).
5. `content` : `proxy_pass` vers le service, avec l'identité injectée.
6. Journal d'accès au retour.

Les appels de `syscad-dossiers` vers `syscad-traitement` restent **directs** (spécification des dossiers, section 7) : ils ne repassent pas par la gateway, qui ne sert que les clients.

## 3. Routage

| Priorité | Motif | Destination | Réglages propres |
| --- | --- | --- | --- |
| 1 | `= /api/v1/imports` | traitement | Corps 105 Mo, flux direct, débit réduit |
| 2 | `~ ^/api/v1/parcelles/[^/]+/dossier/pieces(/\|$)` | dossiers | Corps 6 Mo, `no-store` |
| 3 | `~ ^/api/v1/parcelles/[^/]+/(dossier\|demandes)(/\|$)` | dossiers | `no-store` (données personnelles) |
| 4 | `~ ^/api/v1/exports(/\|$)` | traitement | Lecture jusqu'à 120 s, débit réduit |
| 5 | `~ ^/api/v1/(parcelles\|imports\|couches)(/\|$)` | traitement | Réglages communs |
| 6 | `/` et tout autre chemin | 404 `ROUTE_INCONNUE` | |
| | `= /gateway/health` | gateway | Sans authentification |
| | `= /gateway/health/traitement`, `/dossiers` | services (`/actuator/health`) | Sans authentification |
| | `= /docs/traitement.json`, `/docs/dossiers.json` | services (`/v3/api-docs`) | Publics en développement |

L'ordre compte : `/api/v1/parcelles/{id}/historique` va à *traitement*, `/api/v1/parcelles/{id}/dossier/historique` va à *dossiers*. Cette formulation couvre aussi `/dossier` et `/demandes` sans suffixe, ce que l'ancien motif `/dossier**` de la spécification de traitement ne faisait pas.

## 4. Décisions

| N° | Décision | Choix par défaut | Alternative et déclencheur |
| --- | --- | --- | --- |
| G1 | Produit | Nginx open source, image officielle | |
| G2 | Authentification | Jetons opaques de développement (`map`) vérifiés par `auth_request` | Vrais jetons JWT : voir section 8 |
| G3 | Autorisation | Dans les services ; la gateway ne fait que de l'authentification | |
| G4 | TLS | Hors prototype (HTTP local) | Exercice 9 ; obligatoire hors poste local |
| G5 | Exécution | Gateway en conteneur, services sur l'hôte | Tout en conteneurs sur un réseau interne (section 7) |
| G6 | Débit | 20 req/s par IP, 10 req/s par utilisateur, 10 imports ou exports par minute | À ajuster avec l'usage réel |
| G7 | CORS | Origines `localhost` et `127.0.0.1` seulement | Liste explicite du frontend déployé |
| G8 | Cache | Aucun | Couches : possible si la clé inclut le rôle (section 8) |
| G9 | OpenAPI | Deux contrats exposés séparément | Agrégation dans une interface unique |

Le prototype garde les codes d'erreur de la gateway distincts de ceux des services :

| Statut | Code | Cause |
| --- | --- | --- |
| 400 | `REQUETE_INVALIDE` | Chemin ambigu (`..`, `%2e`, `%2f`, `%5c`) |
| 401 | `AUTHENTIFICATION_REQUISE` | Jeton absent ou inconnu |
| 404 | `ROUTE_INCONNUE` | Aucune route (un 404 d'un service garde son propre code) |
| 405 | `METHODE_NON_AUTORISEE` | Autre que GET, HEAD, POST, PUT, OPTIONS |
| 413 | `CORPS_TROP_VOLUMINEUX` | Au-delà de la limite de la route |
| 429 | `TROP_DE_REQUETES` | Limite de débit (avec `Retry-After`) |
| 502, 503 | `SERVICE_AMONT_INDISPONIBLE` | Service injoignable |
| 504 | `SERVICE_AMONT_DELAI_DEPASSE` | Service trop lent |

## 5. Sécurité

- **Identité jamais reprise du client.** `X-User-Id` et `X-User-Role` sont toujours réécrits par `proxy_set_header`. Le jeton (`Authorization`) n'est pas transmis aux services.
- **Services non joignables directement.** Les services font confiance aux en-têtes d'identité : si un client peut les joindre sans la gateway, il peut forger n'importe quel rôle. En prototype ils écoutent sur l'hôte et cela reste possible ; à corriger en conteneurisant (section 7).
- **Chemins ambigus refusés.** Nginx route sur l'URI normalisé mais transmet l'URI brut quand `proxy_pass` n'a pas de partie chemin : un `..` pourrait envoyer une requête vers une route différente de celle contrôlée.
- **Pas de suppression, pas de cache.** Seules les cinq méthodes utilisées sont admises ; les réponses dossier portent `Cache-Control: no-store`.
- **Journaux sobres.** Identifiant de requête, utilisateur, rôle, chemin, statuts, durées. Ni jeton, ni corps.
- **Jetons de développement.** Chaînes courtes, valables sur poste local seulement. Les vrais jetons ne se règlent pas par un fichier de correspondance.

## 6. Concepts Nginx et où les voir

| Concept | Où | À retenir |
| --- | --- | --- |
| Contextes `main`, `events`, `http`, `server`, `location` | `nginx.conf`, `40-server.conf` | Une directive vit dans certains contextes seulement et hérite du niveau supérieur |
| Choix de `location` | `40-server.conf` | Exacte `=` d'abord ; sinon meilleur préfixe, puis regex dans l'ordre d'écriture, la première gagne. Un préfixe `^~` empêche les regex |
| `map` | `10-maps.conf` | Variable calculée à la demande ; la `map` d'identité alimente le routage, les journaux et les limites |
| Variables intégrées | `$request_id`, `$remote_addr`, `$upstream_addr` | Visibles dans le journal JSON |
| Phases | `api-common.conf` | `rewrite` (if, return) précède `preaccess` (limit_req) puis `access` (auth_request) |
| `auth_request` | `/_auth` | Sous-requête interne ; sa configuration est propre (voir `client_max_body_size 0`) |
| Héritage de `add_header` | `api-common.conf`, `errors.inc` | Défini dans une location, il **remplace** tout ce qui venait du dessus : on réinclut les snippets partout |
| `proxy_pass` avec ou sans chemin | routes et `/gateway/health/...` | Sans chemin : URI d'origine inchangé. Avec chemin : remplacé |
| `upstream` et `keepalive` | `00-upstreams.conf.template` | Connexions réutilisées, d'où `proxy_http_version 1.1` et `Connection ""` |
| `limit_req` | `30-limits.conf` | `rate` est le débit moyen, `burst` la file tolérée, `nodelay` ne retarde pas la rafale |
| `error_page` et locations nommées | `errors.inc` | Seules les erreurs **produites par Nginx** sont réécrites (`proxy_intercept_errors off`) |
| Modèles (`templates/`) | image officielle | `envsubst` remplace les variables d'environnement définies, pas les `$variables` Nginx |
| `nginx -t`, `-T`, `-s reload` | README | Valider, afficher la configuration assemblée, recharger sans coupure |

ETag : la compression de Nginx transforme un ETag fort en faible. Les ETag des services sont déjà faibles (`W/"3"`), ce qui rend le verrouillage optimiste (`If-Match`) insensible à la compression.

## 7. Mise en place et alignement des services

1. Dépôt `syscad-gateway`, copier `.env.example` et `identities.map.example` (README).
2. Démarrer d'abord avec les faux services : `bash scripts/smoke-test.sh mock`.
3. Puis avec les vrais services : `bash scripts/smoke-test.sh real`.

Points à aligner dans les services et les spécifications :

| Point | Action |
| --- | --- |
| Spécification traitement, section 10 | Remplacer le motif de priorité 1 par celui de la section 3 de ce document |
| Contrat OpenAPI | La gateway suppose `/v3/api-docs` (valeur par défaut de springdoc) : à vérifier dans chaque service |
| Santé | La gateway suppose `/actuator/health`, déjà prévu |
| Taille des imports | `SYSCAD_UPLOAD_MAX_MB` (100) et la limite de la route (105 Mo) doivent évoluer ensemble |
| Absence de lien direct | Hors prototype : conteneuriser les deux services sur un réseau Docker sans port publié, la gateway étant seule à publier un port |
| Hôte Docker | Sous Docker Desktop, `host.docker.internal` joint généralement un service lancé sur l'hôte. Sous Linux, le service doit écouter sur l'interface du pont Docker (ou `0.0.0.0`) |
| URL absolues | Le prototype n'en produit pas (`Location` relatif). Sinon, activer la prise en compte de `X-Forwarded-*` côté Spring |
| Tests réels | `ecarts.md` indique que l'import n'est pas persisté et que l'export ne produit pas encore de fichier : ces routes ne pourront pas être validées de bout en bout avant |

## 8. Évolutions possibles

- **Vrais jetons (JWT).** Nginx open source ne valide pas nativement les JWT (fonction de la version commerciale). La suite logique du prototype : remplacer la sous-requête `/_auth` par un `proxy_pass` vers un petit service d'authentification ou un serveur d'identité ; il valide le jeton et renvoie l'identité, que la gateway copie dans `X-User-Id` et `X-User-Role` avec `auth_request_set`. Les routes ne changent pas.
- **TLS.** `listen 443 ssl`, certificat auto-signé en développement, redirection du port 80, `Strict-Transport-Security` une fois le HTTPS en place.
- **Cache des couches.** Les couches GeoJSON sont filtrées par rôle : une clé de cache sans le rôle ferait fuiter des champs. La clé devra contenir `$syscad_user_role` en plus de l'URI. À n'étudier qu'en cas de lenteur mesurée ; non mis en place ni testé ici.
- **Tuiles.** La route des tuiles est réservée (spécification de traitement, section 4.7) ; le cache et les requêtes partielles (`Range`) y seraient utiles.
- **Haute disponibilité.** Plusieurs instances d'un service dans un `upstream` : à envisager seulement avec un besoin réel.

## 9. Parcours d'apprentissage

Chaque expérience se fait en modifiant un fichier, `docker compose exec gateway nginx -t`, `nginx -s reload`, puis en observant.

1. **Lire la configuration assemblée.** `docker compose exec gateway nginx -T | less`. Retrouver chaque fichier inclus.
2. **L'ordre des regex.** Inverser les locations 3 et 5 dans `40-server.conf`. Relancer les tests : les dossiers partent chez *traitement*. Expliquer pourquoi.
3. **Un nouveau jeton.** Ajouter une ligne dans `identities.map`, recharger, observer l'identité dans le journal JSON.
4. **`add_header` et héritage.** Retirer l'inclusion de `cors.conf` d'une seule location : l'en-tête disparaît pour cette route seulement.
5. **Les phases.** Dans une location, remplacer `auth_request /_auth;` par `if ($syscad_user_id = "") { return 401; }`. Prédire d'abord, puis vérifier avec une rafale de requêtes sans jeton : sont-elles encore comptées par `per_ip` ? (Indice : `return` s'exécute en phase `rewrite`, `limit_req` en `preaccess`.)
6. **Le débit.** Passer `rate` à `2r/s`, lancer 30 requêtes en rafale, comparer avec et sans `nodelay`.
7. **Les pannes.** Arrêter un faux service : 502 ; ajouter un délai au faux service : 504 ; vérifier qu'un 404 d'un service garde son propre code.
8. **Les journaux.** `docker compose logs gateway` filtré avec `jq` : taux d'erreurs par route, requêtes les plus lentes.
9. **TLS.** Générer un certificat auto-signé avec `openssl`, activer le port 443, vérifier avec `curl -k`.
10. **L'authentification externe.** Remplacer `/_auth` par un `proxy_pass` vers le faux service et transmettre l'identité renvoyée avec `auth_request_set`.

## 10. État de la validation

Validation historique dans un environnement de test avec Nginx 1.24 (paquet Ubuntu), des faux services Python et `curl` : syntaxe (`nginx -t`), 51 vérifications de `smoke-test.sh mock` (authentification, 16 routes, anti-usurpation, en-têtes non dupliqués, tailles, CORS, débit), ainsi que, séparément, le 502 (service arrêté), le 504 (service lent) et le passage intact d'une erreur métier d'un service. Depuis, trois vérifications de routage ont été ajoutées et le mode `SMOKE_QUICK=1` évite les grosses charges et la rafale de débit.

Validation locale le 1 décembre 2026 : fichiers Compose valides, `nginx -t` réussi dans `nginx:1.28-alpine`, smoke mock rapide (46/46) et smoke réel (18/18). La résolution DNS IPv4 des services hôte a aussi été vérifiée sous Docker Desktop.

**Non validé** : import proche de 100 Mo, charge et débit en environnement réel. Le mode rapide ignore les charges importantes et le test de débit. Les tags d'images sont à vérifier à la date du développement. Les jetons de développement et la matrice de débit restent des hypothèses de prototype.
