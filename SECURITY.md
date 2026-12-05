# Sécurité

Version : 1.0.0  
Dernière mise à jour : 2026-12-05 14:20:19 (Europe/Paris)

## Périmètre

PowerShell-MCP-Windows donne à un utilisateur autorisé la capacité d'exécuter des scripts PowerShell arbitraires avec les droits du processus MCP. Lorsque le serveur est lancé avec élévation UAC, cela peut donner un contrôle administrateur complet de la machine.

Toute vulnérabilité permettant un accès non autorisé au tunnel, une fuite de clé runtime, une exécution inattendue ou un contournement des limites de sécurité doit être traitée comme sensible.

## Signaler une vulnérabilité

- Ne publiez pas de vulnérabilité, de preuve d'exploitation, de clé, de journal sensible ou de configuration privée dans une issue ou une discussion publique.
- Si le dépôt propose le signalement privé de vulnérabilité, utilisez **Security → Report a vulnerability** sur GitHub.
- Si cette option n'est pas disponible, contactez le mainteneur par les moyens privés indiqués sur son profil GitHub : https://github.com/Nabouna32. Décrivez le problème sans joindre de secret réel.

Le signalement privé dépend des fonctionnalités activées sur le dépôt et peut ne pas être disponible. Aucun délai de réponse ou de correction n'est garanti.

## Versions et mises à jour

Le signalement concerne en priorité la version courante du dépôt et la dernière version publiée, lorsqu'une version publiée existe. Les correctifs sont préparés sur une branche puis soumis à la CI avant intégration dans `main`.

## Précautions pour les utilisateurs

- N'autorisez l'accès au tunnel qu'aux personnes et espaces de travail qui doivent réellement administrer ce PC.
- Ne partagez jamais la clé runtime, le fichier DPAPI, la configuration locale ou des journaux contenant des informations sensibles.
- N'exposez pas le serveur sur un endpoint HTTP public non authentifié.
- Une clé runtime OpenAI n'est pas une clé API de modèle ; ne la placez jamais dans une issue, une PR ou un fichier du dépôt.
