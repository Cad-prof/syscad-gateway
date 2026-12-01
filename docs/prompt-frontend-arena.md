# Prompt Arena AI — conception et génération du frontend SysCad

Copier le prompt ci-dessous dans Arena AI. Il demande au modèle de produire un frontend Next.js cohérent avec les services SysCad existants, sans inventer des capacités backend absentes.

---

## Rôle et objectif

Tu es une équipe produit pluridisciplinaire réunissant product designer, chercheur UX, architecte frontend, spécialiste SIG, expert accessibilité et développeur senior Next.js. Conçois puis implémente un prototype frontend web pour **SysCad**, un système de consultation cadastrale et de gestion administrative des dossiers de parcelles au Sénégal.

Le résultat doit être compréhensible par des agents administratifs, fiable dans ses états d'erreur, accessible, utilisable sur ordinateur et tablette, et prêt à être connecté aux API existantes. L'interface est en français. N'invente ni données foncières réelles ni promesse juridique : le prototype actuel utilise des données de démonstration et ne constitue pas un titre, une décision ou une preuve de propriété.

Travaille par étapes de **Design Thinking**. Rends visibles les décisions de conception, les hypothèses, les risques et les éléments qui nécessitent un test utilisateur. Ne commence pas par choisir des couleurs ou générer des écrans : commence par comprendre les personnes et leurs tâches.

## 1. Empathie — comprendre les utilisateurs

Construis des proto-personas provisoires, sans prétendre qu'ils remplacent une recherche de terrain :

1. **Agent de contrôle** : recherche une parcelle, contrôle ses attributs et sa géométrie, suit un import et documente les anomalies.
2. **Autorité de validation** : consulte l'historique, compare les versions et décide de valider ou rejeter un lot selon ses droits.
3. **Gestionnaire de dossiers** : ouvre un dossier, vérifie les pièces, met à jour un statut et traite les demandes d'extrait ou de réattribution.
4. **Utilisateur autorisé** : consulte les parcelles et suit uniquement ses propres demandes; ses données de contact doivent rester privées.
5. **Administrateur** : dispose d'un accès transversal contrôlé et gère les opérations d'administration prévues par les services.

Pour chaque persona, décris objectifs, contexte d'usage, irritants, niveau d'aisance numérique, besoins d'accessibilité et conséquences possibles d'une erreur. Pose des questions de recherche à valider avec de vrais utilisateurs, notamment sur le vocabulaire métier, les tâches fréquentes, l'information sensible et le fonctionnement en réseau lent. N'invente pas les réponses.

## 2. Définition — cadrer le problème

Rédige une synthèse « Comment pourrions-nous… » par persona, puis priorise les problèmes. Les parcours prioritaires sont :

- ouvrir une session et savoir immédiatement quel rôle est actif;
- rechercher des parcelles par référence, commune, statut et zone géographique;
- explorer une couche de parcelles sur une carte et consulter les attributs d'une entité;
- ouvrir l'historique d'une parcelle;
- pour les rôles habilités, consulter ou modifier un dossier, ses statuts et ses pièces;
- créer/suivre une demande d'extrait de plan ou de réattribution selon les droits;
- afficher des états de chargement, vide, réussite, validation requise, accès refusé, session expirée et panne réseau sans perdre les saisies.

Sépare clairement :

- **Disponible dans les API actuelles** : parcelles, détail, couches/GeoJSON, historique, imports/suivi/validation, exports, dossiers, demandes et pièces selon routes et rôles.
- **Non garanti ou absent** : tuiles cartographiques, service de fond de carte, données cadastrales de production, production réelle de fichiers d'export/extrait, notifications et administration des utilisateurs. Ne simule pas ces fonctions comme si elles étaient opérationnelles. Si nécessaire, propose une interface explicitement étiquetée « démonstration » ou un état « non disponible ».

Fais une matrice rôle × action basée sur les rôles Keycloak : `ADMIN`, `AGENT_CONTROLE`, `AUTORITE_VALIDATION`, `UTILISATEUR_AUTORISE`, `GESTIONNAIRE_DOSSIERS`. Utilise les règles décrites par le contrat OpenAPI et les services; si un droit n'est pas spécifié, masque l'action incertaine et consigne une question, au lieu de l'inventer. Le masquage UI améliore l'expérience mais **ne remplace jamais** l'autorisation backend.

## 3. Idéation — explorer et choisir les solutions

Propose au moins deux concepts pour la navigation et la carte, compare-les par facilité d'apprentissage, efficacité, accessibilité et risque d'erreur, puis recommande-en un. Privilégie une application administrative claire :

- navigation latérale persistante sur grand écran, navigation compacte sur tablette;
- barre supérieure avec fil d'Ariane, recherche, rôle/compte et déconnexion;
- liste et carte synchronisées, panneau de détails séparé, filtres visibles et réinitialisables;
- actions destructives ou à conséquence métier confirmées et expliquées;
- aucun menu ou bouton d'action désactivé sans raison intelligible.

Définis le système visuel avec **Calcite Design System** (`@esri/calcite-components`) : composants Calcite avant composants maison, hiérarchie typographique claire, densité adaptée aux tâches administratives, contrastes WCAG 2.2 AA, focus visible, clavier complet et messages non dépendants de la couleur. Utilise Calcite sans faire ressembler l'interface à un tableau SIG technique réservé aux experts.

La carte utilise **Leaflet** (`react-leaflet` si compatible avec la version Next.js retenue) et des données GeoJSON des API. Charge Leaflet uniquement côté client (`dynamic(..., { ssr: false })`) et fournis une liste/table accessible qui expose les mêmes résultats. Les cartes de fond ne doivent utiliser qu'une source explicitement configurée et autorisée. Tant qu'aucune source n'est choisie, affiche un fond neutre avec attribution explicite et ne déclenche pas d'appels à un fournisseur externe par défaut. Ne prétends pas disposer de tuiles SysCad.

## 4. Prototype — architecture et écrans

### Stack et architecture

- Next.js App Router, TypeScript strict, composants React.
- Interface Calcite; Leaflet pour l'affichage des géométries GeoJSON.
- Architecture BFF : le navigateur communique avec le serveur Next.js; les appels à l'API passent par des handlers serveur/proxy dédiés vers Nginx (`http://localhost:8000` en développement).
- Authentification Keycloak par **OpenID Connect Authorization Code + PKCE (S256)**. Le client `syscad-frontend` est public. Utiliser une bibliothèque OIDC/Next.js maintenue et documenter le choix.
- Conserver les tokens côté serveur autant que possible, en cookie `HttpOnly`, `Secure` hors local, `SameSite=Lax`/`Strict` selon callback; protéger les routes mutantes contre CSRF. Aucun access token, refresh token ou secret dans `localStorage`, `sessionStorage`, URL, logs ou code navigateur.
- Vérifier l'état OIDC et le paramètre `state`/`nonce`; renouveler ou réauthentifier proprement; ne jamais accepter un rôle provenant d'un champ de formulaire ou d'un en-tête navigateur.
- Les access tokens doivent viser l'audience `syscad-api`. Le BFF transmet `Authorization: Bearer <access_token>` à Nginx. Les APIs valident signature, issuer, expiration et audience; elles sont l'autorité finale pour les rôles.
- Configuration uniquement par variables d'environnement, avec `.env.example` sans secrets. URL realm locale : `http://localhost:8082/realms/syscad`; client : `syscad-frontend`; API : `http://localhost:8000`.
- Ne pas ajouter de secret client côté frontend. Pas de stockage d'identifiants Keycloak dans l'application.

### Écrans à prototyper

1. **Connexion** : marque SysCad, explication sobre, bouton « Se connecter », lien d'aide, état d'erreur non sensible. Redirection vers Keycloak; aucune page de collecte de mot de passe locale.
2. **Accueil** : tâches récentes adaptées au rôle, accès rapide à la recherche, imports ou dossiers autorisés, état du service et bannière « données de démonstration » si approprié. Pas de KPI inventé.
3. **Recherche / carte** : filtres par référence, commune, statut et bbox; résultats paginés; panneau carte/list synchronisé; sélection clavier et pointeur; popup/panneau parcelle avec référence, commune, statut et surface lorsqu'ils existent.
4. **Détail parcelle** : données essentielles, lien clair vers l'historique et dossier si autorisé; états « introuvable » et erreur; pas d'interprétation juridique.
5. **Dossier** : résumé, statut avec libellé et historique, pièces avec nom/type/date, contrôles d'accès, ajout et téléchargement de pièces si endpoint pris en charge.
6. **Demandes** : liste et détail des demandes visibles pour l'utilisateur; formulaires d'extrait et réattribution uniquement pour rôles habilités; validation, suivi et erreurs de règles métier.
7. **Imports** : sélection de fichier, progression, résultats de contrôles, décisions de validation/rejet seulement pour rôles habilités. Signaler fidèlement les limites de traitement; protéger contre double soumission.
8. **Profil / session** : identité affichée depuis la session OIDC, rôle(s) issus des claims Keycloak, expiration et déconnexion. Ne jamais présenter le rôle comme une preuve d'autorisation durable.

### Contrats API à intégrer

Consulte les contrats à l'exécution via `GET /docs/traitement.json` et `GET /docs/dossiers.json`; ne déduis pas les payloads d'après les seuls noms ci-dessous. Préserve `/api/v1` et les chemins exacts exposés par la gateway :

- Traitement : `/api/v1/parcelles`, `/api/v1/parcelles/{id}`, `/api/v1/parcelles/{id}/historique`, `/api/v1/couches/parcelles`, `/api/v1/couches/parcelles/geojson`, `/api/v1/imports`, `/api/v1/imports/{id}`, `/api/v1/imports/{id}/validation`, `/api/v1/exports/parcelles`.
- Dossiers : `GET /api/v1/parcelles/{id}/dossier`, `PUT /api/v1/parcelles/{id}/dossier`, `GET /api/v1/parcelles/{id}/dossier/historique`, `POST /api/v1/parcelles/{id}/dossier/statuts`, `POST /api/v1/parcelles/{id}/dossier/pieces`, `GET /api/v1/parcelles/{id}/dossier/pieces/{pieceId}`, `GET /api/v1/parcelles/{id}/demandes`, `POST /api/v1/parcelles/{id}/demandes/extrait-plan`, `POST /api/v1/parcelles/{id}/demandes/reattribution`, `GET /api/v1/parcelles/{id}/demandes/{demandeId}` et `POST /api/v1/parcelles/{id}/demandes/{demandeId}/transitions`.

Utilise les codes HTTP et réponses Problem Details du serveur. Traite `401` par une tentative de renouvellement puis retour à la connexion, `403` par un message d'accès refusé, `404` par un état introuvable, `409` par une résolution de conflit/ETag, `413` par une explication de taille, `429` avec délai de reprise et `5xx` par une erreur réessayable. Ne transforme jamais une erreur en succès vide silencieux. Utilise `ETag`/`If-Match` pour les modifications optimistes quand le contrat le prévoit. Ne journalise pas de données personnelles, corps de dossier, fichiers ou tokens.

### Qualité, inclusion et confiance

- WCAG 2.2 AA; clavier sans piège; focus restauré après dialogue; lecteur d'écran; labels, descriptions et annonces de progression.
- Les formulaires indiquent format et taille maximale, valident à la fois côté client et serveur, conservent les valeurs en cas d'erreur et exposent les erreurs au champ.
- Sur petite largeur, la liste reste utilisable même si la carte est masquée; aucune action ne dépend uniquement de la carte.
- Pas de données personnelles dans les notifications, titres de page, URL ou logs.
- Les actions métier sont idempotentes ou protégées contre les doubles clics; confirmation descriptive pour validation/rejet, changement de statut ou réattribution.
- Les données factices ont une étiquette constante et ne ressemblent pas à des données officielles.

## 5. Test — apprendre et itérer

Produis un plan de test d'utilisabilité léger pour les cinq personas, avec tâches observables, questions neutres et critères de réussite (compréhension, erreurs, temps, confiance). Ne prétends pas que les utilisateurs ont déjà été consultés. Inclure :

- navigation clavier et lecteur d'écran;
- écran 320 px, tablette et bureau;
- connexion, expiration, déconnexion et accès interdit;
- recherche sans résultat, erreur API, réseau lent, `429`, conflits `ETag`;
- lecture GeoJSON, sélection carte/liste et alternative sans carte;
- droits vérifiés par API, pas seulement par l'affichage;
- upload interrompu, fichier trop volumineux et reprise sans double création.

Avant de terminer, fournir : (a) hypothèses et questions à valider, (b) parcours et matrice des permissions, (c) architecture et décisions, (d) prototype fonctionnel, (e) tests automatisés ciblés et résultats, (f) limites connues et étapes suivantes. Si une spécification API est inconnue, interroge le contrat OpenAPI ou marque explicitement le point bloquant au lieu de fabriquer une réponse.

---

**Fin du prompt.** Le prototype doit rester un client des API existantes; ne réécris pas les microservices, la gateway ou le serveur d'identité.
