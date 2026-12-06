# PowerShell MCP Windows

Version : 0.1.22  
Dernière mise à jour : 2026-12-06 10:02:00 (Europe/Paris)

Serveur [Model Context Protocol (MCP)](https://modelcontextprotocol.io/) pour exécuter des scripts PowerShell sur un PC Windows à travers **OpenAI Secure MCP Tunnel**.

Ce dépôt est indépendant de Nabouna-MCP. Il utilise son propre identifiant de tunnel et son propre processus.

> [!WARNING]
> **Ce serveur donne accès à l'exécution de scripts PowerShell arbitraires.** Lorsqu'il est lancé avec élévation UAC, les appels MCP disposent des privilèges administrateur du processus. N'accordez l'accès au tunnel qu'à des personnes et à un espace de travail de confiance.

> **État du projet : pré-lancement.** Les tests automatisés et simulations CI sont en place. La validation d'une installation réelle, de la clé runtime et de l'association au bon espace de travail reste à confirmer sur le PC cible.

## Fonctionnalités

- Deux modes au choix dans `Setup.cmd` : portable dans le dossier choisi ou installation classique dans Program Files.
- À chaque version publiée, une archive ZIP prête à utiliser et sa somme SHA-256 sont jointes aux [Releases GitHub](https://github.com/Nabouna32/PowerShell-MCP-Windows/releases).
- Au démarrage, vérifie les Releases stables et propose explicitement d'installer une mise à jour ou de la reporter.
- Démarrage avec `Start.cmd` depuis le dossier portable ou depuis le dépôt pour rediriger vers l'installation classique.
- L'affichage interactif de Setup et Start utilise la version PowerShell compatible la plus récente déjà installée, préversion comprise. Un amorçage discret sous Windows PowerShell 5.1 détecte ce moteur ; 5.1 ne sert à l'exécution que si aucun PowerShell 7 compatible n'est disponible.
- Tunnel sécurisé dédié, sans port entrant à ouvrir sur le PC.
- Clé runtime saisie sans affichage en clair et protégée localement par DPAPI CurrentUser.
- Verrou exclusif local pour empêcher deux installations ou démarrages simultanés sous le même profil Windows.
- Journaux colorés avec heure locale, niveau, composant et durée des appels MCP ; les diagnostics restent séparés du flux stdio.
- Délai d'exécution configurable et sortie limitée à 4 Mio par appel.
- Quatre commandes PowerShell simultanées au maximum ; les appels supplémentaires sont refusés explicitement.
- Arrêt de l'arbre de processus demandé en cas de timeout ou de dépassement de sortie, avec erreur explicite si Windows ne confirme pas l'arrêt.

## Prérequis

- Windows 10 ou 11.
- Windows PowerShell 5.1 est le moteur de compatibilité fourni par Windows. Si PowerShell 7 est installé, Setup et Start sélectionnent automatiquement la version PowerShell disponible dans l'environnement de l'utilisateur ; aucune version PowerShell n'est téléchargée.
- Node.js 22 ou supérieur installé pour tous les utilisateurs sous Program Files, avec npm.cmd dans le même dossier. Les installations Node.js propres à un profil utilisateur ne sont pas acceptées pour l'exécution élevée.
- Un tunnel OpenAI dédié et une clé runtime autorisée à l'utiliser.
- Un compte Windows autorisé à effectuer l'élévation UAC.

## Démarrage rapide

1. Téléchargez l'archive ZIP de la [dernière Release officielle](https://github.com/Nabouna32/PowerShell-MCP-Windows/releases/latest) et extrayez-la dans le dossier souhaité. Le clonage Git est réservé au développement.
2. Créer un tunnel distinct dans [les paramètres OpenAI](https://platform.openai.com/settings/organization/tunnels). Ne réutilisez pas le tunnel d'un autre serveur.
3. Associer le tunnel à l'organisation Platform et à l'espace de travail ChatGPT cible. La création nécessite Tunnels Read + Manage ; la clé runtime doit avoir Tunnels Read + Use.
4. Lancez `Setup.cmd` et choisissez **Portable** pour rester dans ce dossier ou **Program Files** pour installer une copie classique. Acceptez la demande UAC nécessaire au démarrage administrateur.
5. Suivez les invites pour configurer le tunnel et saisir la clé runtime masquée. Node.js doit être installé pour tous les utilisateurs sous Program Files ; les dépendances MCP sont installées dans le dossier du mode choisi.
6. Lancez `Start.cmd` depuis le dossier portable, ou depuis le dépôt pour démarrer la copie installée dans Program Files. Les deux modes conservent les privilèges administrateur et l'exécution PowerShell arbitraire.

Pour les détails, les emplacements locaux, les contrôles et le dépannage, consultez le [guide d'installation](docs/INSTALLATION.md).

## Outil MCP

### `powershell_execute`

| Paramètre | Type | Description |
|---|---|---|
| `script` | chaîne obligatoire | Script PowerShell à exécuter. |
| `workingDirectory` | chaîne facultative | Chemin facultatif ; s'il est fourni, il doit désigner un répertoire existant. Le répertoire courant du serveur est utilisé s'il est omis. |
| `timeoutSeconds` | entier facultatif | Délai de 1 à 100 secondes ; 90 par défaut. |

La sortie standard et la sortie d'erreur sont renvoyées dans le résultat MCP. Un code de sortie non nul, un timeout ou une sortie tronquée est signalé comme une erreur d'exécution.

Aucune liste blanche de commandes n'est appliquée : cette capacité est volontaire et implique que chaque personne autorisée à appeler le tunnel doit être considérée comme autorisée à administrer la machine.

## Documentation

- [Installation, configuration et dépannage](docs/INSTALLATION.md)
- [Guide officiel OpenAI Secure MCP Tunnel](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)
- [Permissions des tunnels OpenAI](https://github.com/openai/tunnel-client/blob/master/docs/permissions.md)
- [Architecture et limites de confiance](docs/ARCHITECTURE.md)
- [Tests et intégration continue](docs/TESTING.md)
- [Maintenance des workflows et dépendances](docs/MAINTENANCE.md)
- [Contribuer](CONTRIBUTING.md)
- [Politique de sécurité](SECURITY.md)
- [Obtenir de l'aide](SUPPORT.md)
- [Journal des modifications](CHANGELOG.md)
- [Licences des dépendances tierces](THIRD_PARTY_NOTICES.md)

## Licence et indépendance

Ce dépôt est distribué sous licence [MIT](LICENSE). Les dépendances tierces conservent leurs propres licences.

Ce projet est indépendant d'OpenAI. Il n'est ni développé, ni approuvé, ni maintenu par OpenAI. OpenAI et les noms de ses produits sont des marques de leurs propriétaires respectifs.
