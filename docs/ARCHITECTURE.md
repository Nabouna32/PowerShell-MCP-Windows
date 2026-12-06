# Architecture et limites de confiance

Version : 1.2.2  
Dernière mise à jour : 2026-12-06 10:02:00 (Europe/Paris)

## Vue d'ensemble

Le projet relie un client MCP distant à un processus PowerShell local au moyen d'OpenAI Secure MCP Tunnel et du client officiel `tunnel-client`.

```text
PC Windows
┌──────────────────────────────────────────────────────────┐
│ Lanceur PowerShell (élévation UAC)                        │
│   └── tunnel-client (tunnel sortant sécurisé)             │
│         └── Serveur MCP Node.js (stdio)                   │
│               └── PowerShell 5.1 ou 7 (enfant)           │
└──────────────────────────────────────────────────────────┘
                         │
                         │ Secure MCP Tunnel
                         ▼
              Client MCP / espace de travail autorisé
```

Le serveur n'ouvre pas de port entrant sur le PC. Le tunnel, le serveur MCP et le serveur principal Nabouna-MCP utilisent des processus et des identifiants distincts.

## Cycle de vie

1. Setup.cmd lance Windows PowerShell 5.1 depuis son chemin système explicite. Le script détecte le moteur PowerShell compatible le plus récent dans un emplacement système de confiance, puis effectue un seul transfert vers ce moteur avec élévation UAC.
2. Setup propose le choix entre Program Files et portable. En mode Program Files, les fichiers nécessaires sont copiés sous %ProgramFiles%\PowerShell-MCP-Windows et les ACL donnent le contrôle total à SYSTEM et Administrateurs, avec lecture/exécution pour les utilisateurs. En mode portable, les fichiers restent dans le dossier choisi et ne reçoivent pas ces ACL.
3. Node.js et npm.cmd doivent provenir d'une installation machine sous Program Files dans les deux modes. Les dépendances sont installées dans le dossier applicatif du mode choisi.
4. Le manifeste `scripts/component-versions.json` est lu depuis le dossier d'exécution. Setup vérifie le SHA-256 de l'archive tunnel épinglée pour AMD64 ou ARM64, copie uniquement l'entrée `tunnel-client.exe`, puis vérifie le binaire copié. Les profils et l'état sont stockés sous le dossier d'exécution et TUNNEL_CLIENT_PROFILE_DIR et TUNNEL_CLIENT_STATE_DIR sont forcés vers ces dossiers.
5. La clé runtime est saisie sans écho, convertie en SecureString, puis protégée avec DPAPI CurrentUser. La configuration et le secret sont stockés dans LocalAppData en mode Program Files et dans `.powershell-mcp-data` en mode portable.
6. En mode Program Files, les lanceurs redirigent vers les copies protégées. En mode portable, Start.cmd lance les scripts, modules, dépendances et binaires depuis le dossier portable choisi.
7. Start.cmd sélectionne à nouveau le PowerShell compatible le plus récent dans un emplacement système de confiance et conserve l'élévation administrateur dans les deux modes.
8. Le serveur MCP retire CONTROL_PLANE_API_KEY de son environnement avant de traiter les appels.
9. Lorsqu'un outil est appelé, le serveur lance le binaire indiqué par POWERSHELL_MCP_EXECUTABLE. La clé runtime ne doit pas être héritée par ce processus.

## Modes d'exécution

Setup propose deux modes indépendants :

- **Program Files** : les fichiers applicatifs, dépendances, client tunnel, profils, état et fichiers temporaires sont copiés sous `%ProgramFiles%\PowerShell-MCP-Windows`. Les ACL limitent la modification aux administrateurs et à SYSTEM. La configuration et le secret DPAPI restent dans le profil Windows.
- **Portable** : le même code est exécuté depuis le dossier où se trouvent `Setup.cmd`, `Start.cmd`, `src/` et `scripts/`. Setup ne copie pas le programme dans Program Files. Les dépendances, le binaire tunnel, les profils, l'état, les fichiers temporaires, la configuration et le secret DPAPI sont conservés dans ce dossier, notamment sous `.powershell-mcp-data/` pour les données locales. Le dossier n'est pas protégé par les ACL du mode Program Files et reste modifiable par son propriétaire.

Les deux modes utilisent Node.js et PowerShell provenant d'emplacements système de confiance et lancent le MCP avec élévation administrateur. Le mode portable n'est pas une installation sans privilèges : il conserve volontairement les capacités d'administration et assume que le code exécuté provient d'un dossier modifiable. Le secret DPAPI CurrentUser reste lié au compte Windows qui l'a créé ; déplacer le dossier vers un autre compte ou une autre machine nécessite une nouvelle configuration de la clé.

`portable.json` identifie le mode portable pour que `Start.cmd` et le script PowerShell démarrent depuis le bon dossier. Les données de ce mode sont ignorées par Git.

## Moteur PowerShell

Windows PowerShell 5.1 n'est utilisé que si aucune installation PowerShell 7 compatible et protégée n'est détectée. Les candidats situés dans le profil utilisateur, hors de Program Files ou de Windows, ou modifiables par le compte courant ou ses groupes, sont rejetés. Le binaire retenu doit aussi posséder une signature Microsoft valide.

Le moteur est redétecté à chaque démarrage et transmis au serveur Node.js par `POWERSHELL_MCP_EXECUTABLE`. La signature Authenticode doit être valide et l'attribut d'organisation `O` du certificat signataire doit être exactement `Microsoft Corporation` ; une simple présence de cette chaîne dans le sujet du certificat ne suffit pas. Les anciennes configurations contenant `powerShellExecutable` continuent d'être lues pour le tunnel, mais ce champ historique est ignoré pour la sélection du moteur.

La découverte est tolérante aux erreurs isolées : chaque entrée PATH, dossier d'installation et clé de registre est examinée séparément. Une source inaccessible ou un candidat qui échoue à la validation est signalé et rejeté sans interrompre l'examen des autres. La sélection conserve uniquement les moteurs signés et situés dans les emplacements protégés. Le recours à Windows PowerShell 5.1 n'a lieu qu'après examen de tous les candidats et annonce explicitement la raison.

Si l'utilisateur annule l'UAC, le lanceur retourne le code Windows 1223 et affiche un message explicite. Les autres erreurs de création du processus sont également affichées et retournent un code non nul.

Setup ne télécharge ni n'installe PowerShell. Les installations existantes sont examinées depuis leur chemin d'origine ; la plus récente qui respecte le minimum, la signature Microsoft et la vérification des ACL est sélectionnée. Les chemins de réanalyse (jonctions et liens symboliques) ne sont pas acceptés dans la chaîne vérifiée. La matrice CI indique les versions testées ; elle ne constitue pas une liste blanche.

## Présentation et journaux

Les sorties du client tunnel sont capturées séparément, puis rendues avec l'heure locale `HH:mm:ss`, un niveau coloré (INFO, WARN, ERROR, DEBUG), un composant et les détails utiles. Le serveur Node.js émet ses événements structurés sur `stderr`. Le flux `stdout` reste exclusivement réservé au protocole MCP stdio. Les messages sont expurgés des valeurs de secrets reconnues avant affichage.

## Verrouillage local

Le fichier `runtime.lock` est ouvert avec `FileShare.None` : un seul processus `Setup.cmd` ou `Start.cmd` du même profil Windows peut le détenir. Cela évite les installations concurrentes et les doubles démarrages accidentels. Le fichier reste vide et le système libère le verrou à la fermeture du processus.

Ce verrou est local au profil Windows ; il ne coordonne pas plusieurs comptes Windows ou plusieurs machines. Chaque installation indépendante doit donc utiliser son propre tunnel ID.

## Frontières de sécurité

### Premier lancement et confiance initiale

Le premier lancement de Setup.cmd exécute le programme d'installation depuis le dépôt officiel que le propriétaire a choisi de cloner et dont il accepte explicitement l'élévation UAC. Les chemins Program Files et Windows sont résolus via .NET, pas depuis des variables d'environnement modifiables par l'utilisateur. Aucun certificat de signature de code payant n'est requis. Cette confiance initiale n'est pas une authentification cryptographique indépendante : elle ne protège pas contre une compromission préalable du dépôt GitHub, du compte propriétaire ou de la copie clonée. Un hash ou une clé publique conservés dans le même dépôt ne changeraient pas cette limite.

Après l'installation initiale, les lanceurs redirigent vers les scripts et modules protégés sous Program Files. Le runtime, les profils et l'état du client tunnel sont contrôlés par SYSTEM et Administrateurs ; le groupe Utilisateurs ne dispose que de lecture et d'exécution. Les chemins d'exécution sont vérifiés dans la chaîne des répertoires, le propriétaire et les permissions accordées au compte courant et à ses groupes sont examinés, les droits de suppression des sous-répertoires sont inclus, et les liens/points de réanalyse sont rejetés.

Node.js et npm.cmd doivent provenir d'une installation machine sous Program Files. Le chemin du Node.js utilisé est enregistré dans la configuration locale et revérifié au démarrage. Les variables NODE_ et NPM_CONFIG_ héritées ainsi que les variables de surcharge des autorités TLS (`SSL_CERT_FILE`, `SSL_CERT_DIR`, `CURL_CA_BUNDLE`, `REQUESTS_CA_BUNDLE`, `GIT_SSL_CAINFO`, `GIT_SSL_NO_VERIFY`) sont neutralisées avant l'exécution ; `NODE_TLS_REJECT_UNAUTHORIZED=1` est imposé. npm utilise une configuration et un cache dans le runtime protégé et est installé avec `--ignore-scripts` ; la CI refuse tout hook d'installation non examiné. PATH, COMSPEC, TEMP et TMP sont redéfinis vers des emplacements système ou runtime vérifiés. Les arbres du serveur et des dépendances sont contrôlés récursivement avant exécution. Les installations Node.js propres à un profil utilisateur ne sont pas acceptées pour le processus administrateur.

### Distribution des versions

Les versions publiées sont distribuées sous forme d'une archive ZIP attachée à une GitHub Release. Le workflow refuse un tag qui ne correspond pas à la version de `package.json`, vérifie les fichiers attendus et publie une somme SHA-256 de l'archive. Cette somme permet de détecter une corruption du téléchargement, mais elle est distribuée par la même source GitHub que l'archive : elle ne protège pas contre une compromission du compte propriétaire ou du dépôt. Aucun certificat de signature payant ni service externe n'est requis.

Au démarrage, le script Start appelle un helper temporaire copié depuis le runtime courant. Ce helper consulte l'API GitHub officielle, vérifie la Release stable, demande une confirmation avant téléchargement et valide le tag, les assets, SHA-256, version du paquet et chemins ZIP. L'extraction rejette les chemins sortants, les doublons, les liens symboliques et les archives dépassant les limites prévues.

Le helper prépare les dépendances dans un dossier de staging avec `npm ci --ignore-scripts`. Il remplace uniquement les dossiers et fichiers applicatifs, ainsi que `tunnel-client.exe` après validation de son archive et de son empreinte épinglée dans le manifeste. La configuration, le secret DPAPI, les profils, l'état, les verrous et les données portables ne font pas partie des cibles de remplacement. En cas d'échec pendant le remplacement, les éléments précédents sont restaurés ; si le retour arrière ne peut pas être confirmé, le démarrage est bloqué.

Le helper est exécuté depuis une copie temporaire afin de ne pas remplacer le fichier PowerShell actuellement chargé. Après une mise à jour réussie, Start libère le verrou local puis relance le script mis à jour. La vérification est manuelle : aucun téléchargement ni remplacement silencieux n'est effectué.

Une ancienne installation Program Files nécessite une transition initiale depuis le Setup d'une Release officielle ; une installation portable doit recevoir une première extraction de la Release sur son dossier existant. Cette étape initiale est documentée dans `docs/INSTALLATION.md`.

Le SHA-256 de l'archive Release et celui du client tunnel servent à vérifier l'intégrité par rapport aux valeurs publiées ou épinglées. La somme de l'archive MCP provient du même compte GitHub que le paquet et ne constitue donc pas une racine de confiance indépendante contre la compromission complète du dépôt.

### Privilèges Windows

Les scripts PowerShell s'exécutent avec le jeton du processus MCP. Comme le lanceur démarre le tunnel avec élévation UAC, les commandes exécutées via powershell_execute disposent des privilèges administrateur.

Il n'existe volontairement aucune liste blanche de commandes. Toute personne pouvant appeler l'outil doit être considérée comme ayant un accès d'administration complet à la machine.

### Accès au tunnel

Le contrôle d'accès dépend de l'association du tunnel à l'organisation Platform et au workspace ChatGPT cible, ainsi que des permissions attribuées aux principaux. Créer ou modifier un tunnel nécessite Tunnels Read + Manage ; l'exécution avec la clé runtime nécessite Tunnels Read + Use. L'accès aux serveurs MCP personnalisés dans ChatGPT est un contrôle distinct. Une mauvaise association ou un partage trop large du tunnel élargit directement l'accès à la machine.

Le client de tunnel a besoin d'un accès HTTPS sortant vers api.openai.com:443 ; aucun port entrant n'est requis.

Ne publiez jamais ce serveur sur un endpoint HTTP public non authentifié et ne partagez pas son accès avec des utilisateurs non fiables.

### Protection des secrets

- La clé runtime est stockée hors du dépôt, protégée par DPAPI CurrentUser.
- La clé est fournie au processus de tunnel par la variable CONTROL_PLANE_API_KEY, jamais dans ses arguments.
- Le serveur MCP supprime cette variable de son propre environnement avant d'accepter des appels.
- Les processus PowerShell enfants ne doivent pas recevoir cette clé.
- Les fichiers locaux, les secrets et les journaux sensibles ne doivent jamais être ajoutés au dépôt.

DPAPI CurrentUser protège le secret au repos en le liant au profil et aux identifiants du compte Windows courant. Ce chiffrement n'est pas une frontière de sécurité contre un programme malveillant exécuté sous ce même compte : un tel programme peut demander à DPAPI de déchiffrer le fichier. Il ne protège pas non plus contre un administrateur ou contre la compromission du processus qui détient le secret en mémoire. La suppression de CONTROL_PLANE_API_KEY de l'environnement du serveur empêche sa transmission ordinaire aux processus PowerShell enfants ; elle ne protège pas le secret contre un autre processus disposant des mêmes droits. En cas de suspicion de compromission, révoquez la clé runtime dans OpenAI, créez-en une nouvelle avec uniquement Tunnels Read + Use sur le tunnel concerné, puis reconfigurez localement le serveur sans jamais publier la clé.

## Contrat de l'outil

Le serveur expose `powershell_execute` avec :

- `script` : script PowerShell non vide. Le serveur transmet le script complet sur stdin en UTF-8, lit le flux jusqu'à sa fermeture, puis interprète le contenu en un seul bloc. Cette méthode préserve les scripts multilignes, les here-strings et les fonctions sans placer le script dans les arguments du processus PowerShell.
- `workingDirectory` : chemin facultatif vers un répertoire existant ; un chemin absent, vide ou désignant un fichier est refusé. Lorsqu'il est omis, le serveur utilise explicitement son répertoire de travail courant (`process.cwd()`).
- `timeoutSeconds` : entier de 1 à 100, valeur par défaut 90.

Le serveur accepte au maximum quatre commandes PowerShell simultanées. Un cinquième appel est refusé immédiatement avec une erreur MCP explicite ; il n'est pas mis en file d'attente. Une place est libérée lorsque le processus enfant se termine. Si l'arrêt d'un processus ne peut pas être confirmé, sa place reste réservée tant que le processus n'a pas émis son événement de fermeture.

La sortie standard et la sortie d'erreur sont capturées avec une limite combinée de 4 Mio par appel. En cas de timeout ou de dépassement de cette limite, le serveur demande l'arrêt de l'arbre de processus PowerShell. Si le système ne confirme pas cet arrêt, l'appel échoue explicitement après un délai borné et indique que le processus peut encore être actif.

Le protocole MCP utilise stdout. Les messages de diagnostic du serveur doivent rester sur stderr.

## Surveillance des versions

Le workflow quotidien suit tunnel-client, les lignes LTS Node.js et les séries PowerShell stable/LTS. Il met à jour le manifeste par PR après vérification des releases et des empreintes ; il ne fusionne rien et ne met pas à jour un PC. Le Setup installé utilise sa copie locale protégée du manifeste. Le helper de mise à jour remplace ce manifeste depuis une Release validée et met à jour tunnel-client avec les empreintes épinglées ; il ne consulte pas directement une release « latest » du dépôt OpenAI.
