# Démarrer SysCad localement avec les services conteneurisés

Ce guide lance les trois services applicatifs dans Docker : `syscad-traitement`, `syscad-dossiers` et la gateway Nginx. Les deux bases restent sur l'installation PostgreSQL 18/PostGIS native de Windows, comme prévu par l'architecture locale.

## Prérequis

- Docker Desktop démarré avec le moteur Linux et Docker Compose.
- PostgreSQL 18 actif sur le port `5432`; PostGIS installé pour la base `syscad`.
- JDK 17 et les wrappers Maven des deux projets.
- Ports `8000`, `8080`, `8081` et `8082` disponibles.

## 1. Préparer les configurations locales

Depuis le dossier `syscad-gateway` :

```powershell
if (-not (Test-Path '.env')) { Copy-Item '.env.example' '.env' }
if (-not (Test-Path '..\syscad-traitement\.env')) {
    Copy-Item '..\syscad-traitement\.env.example' '..\syscad-traitement\.env'
}
if (-not (Test-Path '..\syscad-dossiers\.env')) {
    Copy-Item '..\syscad-dossiers\.env.example' '..\syscad-dossiers\.env'
}
```

Renseigner `DB_APP_PASSWORD` et `DB_MIGRATION_PASSWORD` dans les deux `.env` de service. Ces fichiers locaux sont exclus de Git.

Initialiser PostgreSQL, Keycloak et son realm (le script génère les secrets, les stocke dans les `.env` ignorés, et demande le mot de passe administrateur PostgreSQL) :

```powershell
.\scripts\bootstrap-keycloak.ps1
```

Le bootstrap crée/met à jour les bases `syscad`, `syscad_dossiers` et `syscad_keycloak`, les rôles PostgreSQL et privilèges. Il démarre Keycloak, importe le realm `syscad` et attribue le rôle technique minimal `UTILISATEUR_AUTORISE` au compte de service Dossiers.

## 2. Construire les JAR exécutables

Les images de service embarquent les JAR construits sur l'hôte. Depuis `syscad-gateway` :

```powershell
Push-Location '..\syscad-traitement'
.\mvnw.cmd -DskipTests package
Pop-Location

Push-Location '..\syscad-dossiers'
.\mvnw.cmd -DskipTests package
Pop-Location
```

## 3. Démarrer la pile

Arrêter d'abord les lancements Spring effectués directement sur l'hôte si les ports `8080` ou `8081` sont occupés. Ensuite, depuis `syscad-gateway` :

```powershell
docker compose --profile auth -f docker-compose.yml -f docker-compose.local.yml up -d --build
docker compose -f docker-compose.yml -f docker-compose.local.yml ps
```

Le démarrage attend que Traitement soit sain avant Dossiers, puis que les deux services soient sains avant la gateway. Les services joignent PostgreSQL via `host.docker.internal:5432`; les services vérifient les JWT avec le JWKS Keycloak. Dossiers obtient son jeton de service par `client_credentials` avant d'appeler Traitement sur `http://syscad-traitement:8080`.

Vérifier la santé :

```powershell
Invoke-RestMethod 'http://localhost:8000/gateway/health'
Invoke-RestMethod 'http://localhost:8000/gateway/health/traitement'
Invoke-RestMethod 'http://localhost:8000/gateway/health/dossiers'
```

Les API sont accessibles via `http://localhost:8000`; Keycloak est disponible sur `http://localhost:8082`. Les ports `8080` et `8081` sont également publiés sur l'hôte pour le diagnostic local. Dans Keycloak, créer des utilisateurs et leur attribuer au moins un rôle métier parmi `ADMIN`, `AGENT_CONTROLE`, `AUTORITE_VALIDATION`, `UTILISATEUR_AUTORISE`, `GESTIONNAIRE_DOSSIERS`.

Le client OIDC public `syscad-frontend` utilise Authorization Code + PKCE (S256), les redirect URIs locales sur les ports 3000/8000 et une audience `syscad-api`. Le BFF Next.js doit conserver les tokens côté serveur et ne jamais les stocker dans `localStorage`.

Pour les vérifications de routes et de sécurité avec Git Bash :

```bash
bash scripts/smoke-test.sh real
```

## Journaux et arrêt

```powershell
docker compose --profile auth -f docker-compose.yml -f docker-compose.local.yml logs -f keycloak syscad-traitement syscad-dossiers gateway
docker compose --profile auth -f docker-compose.yml -f docker-compose.local.yml down
```

`down` arrête et supprime les conteneurs applicatifs ; les bases restent sur le serveur PostgreSQL natif. Ne pas ajouter `-v` : le stockage de la base est géré par PostgreSQL Windows, pas par ce Compose.

## Rebuild après une modification

Reconstruire d'abord le JAR du service modifié avec `-DskipTests package`, puis relancer :

```powershell
docker compose -f docker-compose.yml -f docker-compose.local.yml up -d --build
```

Le fichier `docker-compose.local.yml` ne démarre volontairement aucun conteneur PostgreSQL. Le profil `container-db` des fichiers Compose de service est une option séparée et ne fait pas partie de cette procédure. Si le realm existe déjà, l'import automatique ne l'écrase pas; les modifications au JSON de realm s'appliquent lors d'une première initialisation ou après une réimportation volontaire.
