# Sécurité

Version : 1.0.7  
Dernière mise à jour : 2026-12-05 15:34:55 (Europe/Paris)

## Périmètre

PowerShell-MCP-Windows donne à un utilisateur autorisé la capacité d'exécuter des scripts PowerShell arbitraires avec les droits du processus MCP. Lorsque le serveur est lancé avec élévation UAC, cela peut donner un contrôle administrateur complet de la machine.

Toute vulnérabilité permettant un accès non autorisé au tunnel, une fuite de clé runtime, une exécution inattendue ou un contournement des limites de sécurité doit être traitée comme sensible.

L'architecture, le chemin des secrets et les limites de confiance sont décrits dans [Architecture](docs/ARCHITECTURE.md).

## Signalements

- Ne publiez pas de vulnérabilité, de preuve d'exploitation, de clé, de journal sensible ou de configuration privée dans une issue ou une discussion publique.
- Si le dépôt propose le signalement privé de vulnérabilité, utilisez **Security → Report a vulnerability** sur GitHub.
- Si cette option n'est pas disponible, contactez le mainteneur par les moyens privés indiqués sur son profil GitHub : https://github.com/Nabouna32. Décrivez le problème sans joindre de secret réel.

Le signalement privé dépend des fonctionnalités activées sur le dépôt et peut ne pas être disponible. Aucun délai de réponse ou de correction n'est garanti.

## Contrôles de sécurité

- **CodeQL** analyse le code JavaScript/TypeScript.
- **Dependabot** surveille les dépendances npm et les actions GitHub.
- **Dependency Review** examine les nouvelles dépendances introduites par une PR et bloque les vulnérabilités de sévérité élevée ou critique.
- **npm audit** est exécuté par la CI avec un seuil élevé.
- **PSScriptAnalyzer 1.25.0** analyse les scripts PowerShell ciblés ; tous les diagnostics Error et Warning bloquent la CI sans exception.

Les scripts PowerShell sont également analysés syntaxiquement et couverts par des tests Windows. Ils ne sont pas couverts par CodeQL. Le périmètre et les limites de chaque contrôle sont décrits dans [Tests et intégration continue](docs/TESTING.md).

Ces contrôles réduisent le risque mais ne constituent pas une garantie d'absence de vulnérabilité. Ils ne remplacent ni une revue humaine ni un audit d'intrusion.

## Précautions pour les utilisateurs

- N'autorisez l'accès au tunnel qu'aux personnes et espaces de travail qui doivent réellement administrer ce PC.
- Ne partagez jamais la clé runtime, le fichier DPAPI, la configuration locale ou des journaux contenant des informations sensibles.
- N'exposez pas le serveur sur un endpoint HTTP public non authentifié.
- Une clé runtime OpenAI n'est pas une clé API de modèle ; ne la placez jamais dans une issue, une PR ou un fichier du dépôt.
