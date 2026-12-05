# Architecture et limites de confiance

Version : 1.0.3  
Dernière mise à jour : 2026-12-05 22:31:30 (Europe/Paris)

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

1. `Setup.cmd` lance le script d'installation sous Windows PowerShell 5.1 et demande l'élévation UAC.
2. Le script installe les dépendances et propose facultativement un moteur MCP : Windows PowerShell 5.1, PowerShell 7.6.6 LTS ou PowerShell 7.7.0 stable. Une version 7 choisie est installée en mode portable dans le dossier local du projet, après vérification SHA-256 et de la signature Microsoft du binaire ; une installation système existante n'est jamais remplacée.
3. Le script télécharge `tunnel-client`, vérifie son empreinte et crée le profil local.
4. La clé runtime est saisie sans écho, convertie en `SecureString`, puis protégée avec DPAPI CurrentUser. Le chemin absolu du moteur choisi est enregistré dans `config.json`.
5. `Setup.cmd` détient un verrou exclusif sur `%LOCALAPPDATA%\PowerShell-MCP-Windows\runtime.lock` pendant toute l'installation ; `Start.cmd` utilise le même verrou pendant toute la durée du tunnel.
6. `Start.cmd` lance le script de démarrage sous Windows PowerShell 5.1 avec élévation.
7. Le script déchiffre la clé pour le processus `tunnel-client`, résout le moteur enregistré et définit `POWERSHELL_MCP_EXECUTABLE`. Le client lance ensuite le serveur MCP Node.js en stdio. Si le lanceur est interrompu avant la fin normale du client, le module demande l'arrêt de son arbre de processus avant de libérer le verrou local.
8. Le serveur MCP retire `CONTROL_PLANE_API_KEY` de son environnement avant de traiter les appels.
9. Lorsqu'un outil est appelé, le serveur lance le binaire indiqué par `POWERSHELL_MCP_EXECUTABLE`. La clé runtime ne doit pas être héritée par ce processus.

## Moteur PowerShell

Windows PowerShell 5.1 reste le moteur historique et le moteur par défaut si l'utilisateur ignore la proposition de Setup. PowerShell 7.6.6 LTS et 7.7.0 stable ont également passé les tests d'intégration Windows et MCP de la CI.

Le choix est enregistré dans `config.json` sous `powerShellExecutable`. Start vérifie que le chemin existe, puis le transmet au serveur Node.js par `POWERSHELL_MCP_EXECUTABLE`. Si le chemin configuré n'existe plus, le démarrage échoue explicitement : il ne bascule pas vers un autre moteur. Les anciennes configurations sans ce champ conservent explicitement Windows PowerShell 5.1.

Les versions 7 installées par Setup sont extraites dans le dossier local du projet et ne modifient pas les installations MSI, Microsoft Update ou winget. Les versions non présentes dans la matrice CI ne sont pas sélectionnées automatiquement.

## Verrouillage local

Le fichier `runtime.lock` est ouvert avec `FileShare.None` : un seul processus `Setup.cmd` ou `Start.cmd` du même profil Windows peut le détenir. Cela évite les installations concurrentes et les doubles démarrages accidentels. Le fichier reste vide et le système libère le verrou à la fermeture du processus.

Ce verrou est local au profil Windows ; il ne coordonne pas plusieurs comptes Windows ou plusieurs machines. Chaque installation indépendante doit donc utiliser son propre tunnel ID.

## Frontières de sécurité

### Privilèges Windows

Les scripts PowerShell s'exécutent avec le jeton du processus MCP. Comme le lanceur démarre le tunnel avec élévation UAC, les commandes exécutées via `powershell_execute` disposent des privilèges administrateur.

Il n'existe volontairement aucune liste blanche de commandes. Toute personne pouvant appeler l'outil doit être considérée comme ayant un accès d'administration complet à la machine.

### Accès au tunnel

Le contrôle d'accès dépend de l'association du tunnel à l'organisation Platform et au workspace ChatGPT cible, ainsi que des permissions attribuées aux principaux. Créer ou modifier un tunnel nécessite Tunnels Read + Manage ; l'exécution avec la clé runtime nécessite Tunnels Read + Use. L'accès aux serveurs MCP personnalisés dans ChatGPT est un contrôle distinct. Une mauvaise association ou un partage trop large du tunnel élargit directement l'accès à la machine.

Le client de tunnel a besoin d'un accès HTTPS sortant vers `api.openai.com:443` ; aucun port entrant n'est requis.

Ne publiez jamais ce serveur sur un endpoint HTTP public non authentifié et ne partagez pas son accès avec des utilisateurs non fiables.

### Protection des secrets

- La clé runtime est stockée hors du dépôt, protégée par DPAPI CurrentUser.
- La clé est fournie au processus de tunnel par la variable `CONTROL_PLANE_API_KEY`, jamais dans ses arguments.
- Le serveur MCP supprime cette variable de son propre environnement avant d'accepter des appels.
- Les processus PowerShell enfants ne doivent pas recevoir cette clé.
- Les fichiers locaux, les secrets et les journaux sensibles ne doivent jamais être ajoutés au dépôt.

DPAPI CurrentUser lie le secret au compte Windows courant ; ce mécanisme n'est pas un coffre-fort multi-utilisateur et ne protège pas contre un code malveillant exécuté avec les mêmes privilèges.

## Contrat de l'outil

Le serveur expose `powershell_execute` avec :

- `script` : script PowerShell non vide ;
- `workingDirectory` : répertoire de travail facultatif ;
- `timeoutSeconds` : entier de 1 à 100, valeur par défaut 90.

La sortie standard et la sortie d'erreur sont capturées avec une limite combinée de 4 Mio par appel. En cas de timeout ou de dépassement de cette limite, le serveur demande l'arrêt de l'arbre de processus PowerShell. Si le système ne confirme pas cet arrêt, l'appel échoue explicitement après un délai borné et indique que le processus peut encore être actif.

Le protocole MCP utilise stdout. Les messages de diagnostic du serveur doivent rester sur stderr.
