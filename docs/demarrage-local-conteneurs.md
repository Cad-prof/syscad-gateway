# Démarrer SysCad localement avec les services conteneurisés

Ce guide lance les trois services applicatifs dans Docker : `syscad-traitement`, `syscad-dossiers` et la gateway Nginx. Les deux bases restent sur l'installation PostgreSQL 18/PostGIS native de Windows, comme prévu par l'architecture locale.

## Prérequis

- Docker Desktop démarré avec le moteur Linux et Docker Compose.
- PostgreSQL 18 actif sur le port `5432`; PostGIS installé pour la base `syscad`.
- JDK 17 et les wrappers Maven des deux projets.
- Ports `8000`, `8080` et `8081` disponibles.

## 1. Préparer les configurations locales

Depuis le dossier `syscad-gateway` :

```powershell
if (-not (Test-Path '.env')) { Copy-Item '.env.example' '.env' }
if (-not (Test-Path 'nginx\gateway\identities.map')) {
    Copy-Item 'nginx\gateway\identities.map.example' 'nginx\gateway\identities.map'
}
if (-not (Test-Path '..\syscad-traitement\.env')) {
    Copy-Item '..\syscad-traitement\.env.example' '..\syscad-traitement\.env'
}
if (-not (Test-Path '..\syscad-dossiers\.env')) {
    Copy-Item '..\syscad-dossiers\.env.example' '..\syscad-dossiers\.env'
}
```

Renseigner `DB_APP_PASSWORD` et `DB_MIGRATION_PASSWORD` dans les deux `.env` de service. Ces fichiers et la table de jetons `identities.map` sont exclus de Git. Les jetons fournis par l'exemple sont réservés au poste de développement.

Initialiser une seule fois les bases et les rôles :

```powershell
.\scripts\bootstrap-local-postgres.ps1
```

Le script demande le mot de passe administrateur PostgreSQL, puis crée/met à jour `syscad`, `syscad_dossiers`, les rôles de service, les privilèges et l'extension PostGIS. Il lit les mots de passe applicatifs depuis les `.env` sans les afficher.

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
docker compose -f docker-compose.yml -f docker-compose.local.yml up -d --build
docker compose -f docker-compose.yml -f docker-compose.local.yml ps
```

Le démarrage attend que Traitement soit sain avant Dossiers, puis que les deux services soient sains avant la gateway. Dans les conteneurs, les services joignent PostgreSQL via `host.docker.internal:5432`; Dossiers appelle Traitement sur `http://syscad-traitement:8080`.

Vérifier la santé :

```powershell
Invoke-RestMethod 'http://localhost:8000/gateway/health'
Invoke-RestMethod 'http://localhost:8000/gateway/health/traitement'
Invoke-RestMethod 'http://localhost:8000/gateway/health/dossiers'
```

Les API sont accessibles via `http://localhost:8000`. Les ports `8080` et `8081` sont également publiés sur l'hôte pour le diagnostic local.

Pour les vérifications de routes et de sécurité avec Git Bash :

```bash
bash scripts/smoke-test.sh real
```

## Journaux et arrêt

```powershell
docker compose -f docker-compose.yml -f docker-compose.local.yml logs -f syscad-traitement syscad-dossiers gateway
docker compose -f docker-compose.yml -f docker-compose.local.yml down
```

`down` arrête et supprime les conteneurs applicatifs ; les bases restent sur le serveur PostgreSQL natif. Ne pas ajouter `-v` : le stockage de la base est géré par PostgreSQL Windows, pas par ce Compose.

## Rebuild après une modification

Reconstruire d'abord le JAR du service modifié avec `-DskipTests package`, puis relancer :

```powershell
docker compose -f docker-compose.yml -f docker-compose.local.yml up -d --build
```

Le fichier `docker-compose.local.yml` ne démarre volontairement aucun conteneur PostgreSQL. Le profil `container-db` des fichiers Compose de service est une option séparée et ne fait pas partie de cette procédure.
