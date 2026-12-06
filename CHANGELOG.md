# Journal des modifications

## En préparation — simplification du runtime et des contraintes

- Conserve Setup.cmd pour configurer le tunnel, enregistrer la clé DPAPI et préparer les dépendances ; Start.cmd reste le lanceur du serveur.
- Supprime les contraintes Program Files, ACL récursives, propriétaire forcé, signature Microsoft et chemins système imposés.
- Laisse l'environnement npm de l'utilisateur intact et retire le .npmrc/cache imposés par Setup et l'updater.
- Supprime la limite de quatre exécutions simultanées et la troncature de sortie à 4 Mio ; le timeout configurable passe de 100 secondes à une heure maximum.
- Les vérifications de mise à jour qui échouent ne bloquent plus le démarrage et ne demandent plus de confirmation inutile ; une nouvelle version disponible reste soumise à confirmation.
- Corrige la lecture des touches dans la saisie masquée de la clé runtime et retire les assertions CI fragiles basées sur le texte exact des scripts.

- Supprime le choix Program Files : le programme reste dans le dossier extrait.
- Accepte les moteurs PowerShell et Node.js accessibles depuis PATH ou configurés explicitement, y compris les installations portables.
- Préserve PATH, TEMP, TMP, PATHEXT et les variables utilisateur ; les commandes npm ne neutralisent plus l'environnement.
- Supprime la signature Microsoft comme condition d'exécution PowerShell et retire le marqueur portable.
- Simplifie Setup, Start et les mises à jour pour le dossier portable unique.
- Supprime les anciens helpers ACL/Program Files, la sélection automatique de versions PowerShell et la surveillance quotidienne des releases PowerShell.


## 0.1.22 — 2026-12-06

- Vérifie les Releases stables au démarrage et demande confirmation avant toute mise à jour.
- Télécharge et valide l'archive de la Release, son SHA-256, sa version et ses chemins ZIP avant extraction.
- Prépare les dépendances dans un dossier de staging avec npm ci --ignore-scripts et met à jour tunnel-client depuis le manifeste épinglé.
- Préserve la configuration, le secret DPAPI, l'identifiant du tunnel, les profils et l'état ; restaure les cibles précédentes en cas d'échec de remplacement.
- Ajoute une transition initiale depuis Setup pour les installations Program Files existantes, sans ressaisie de la clé runtime.
- Ajoute des tests Windows de l'extraction valide et du rejet des chemins ZIP sortants.

## 0.1.21 — 2026-12-06

- Ajoute le choix entre un mode portable exécuté depuis le dossier sélectionné et une installation classique dans Program Files.
- Conserve l'élévation administrateur et l'exécution PowerShell arbitraire dans les deux modes.
- Place les profils, l'état, le client tunnel et les dépendances dans le dossier d'exécution du mode choisi.
- Stocke la configuration et le secret DPAPI du mode portable dans un sous-dossier local ignoré par Git.
- Ajoute des simulations CI des chemins et de l'environnement du mode portable.
- Ajoute la publication des archives ZIP utilisateur et de leur somme SHA-256 dans les GitHub Releases, avec contrôle du tag et du contenu du paquet.

## 0.1.20 — 2026-12-06

- Renforce la validation Authenticode de PowerShell : l'attribut d'organisation du certificat signataire doit être exactement « Microsoft Corporation » ; le nom commun peut varier selon le moteur Windows signé.
- Ajoute des tests de non-régression pour le nom de signataire exact et les noms ressemblants.
- Aligne la documentation d'installation, d'architecture, de tests et de maintenance sur cette règle.

## 0.1.19 — 2026-12-06

- Lit le script PowerShell complet depuis stdin en UTF-8 avant son interprétation ; les scripts multilignes, lignes vides et here-strings ne sont plus découpés en commandes indépendantes.
- Préserve les fonctions définies dans le script, les erreurs non terminantes et les sorties stderr volumineuses.
- Parallélise les tests Node.js 22 et 24 et épingle la validation PowerShell 7.6.10 LTS du runner par version exacte et SHA-256 de `pwsh.exe`.
- Synchronise la version racine de package-lock.json avec package.json.

## 0.1.18 — 2026-12-06

- Refuse explicitement un `workingDirectory` vide, absent ou qui désigne un fichier ; le répertoire courant du serveur reste le comportement documenté lorsque le paramètre est omis.
- Limite à quatre le nombre de commandes PowerShell simultanées et refuse immédiatement les appels supplémentaires sans les mettre en file d'attente.
- Conserve une place de concurrence jusqu'à la fermeture réelle du processus, y compris si l'arrêt ne peut pas être confirmé.
- Clarifie la portée réelle de DPAPI CurrentUser et la procédure de révocation/rotation d'une clé runtime compromise.
- Ajoute des tests Windows pour les répertoires invalides, la saturation à quatre appels et la libération d'une place.

## 0.1.17 — 2026-12-06

- Épingle tunnel-client v0.0.22 dans un manifeste avec SHA-256 distincts pour Windows AMD64 et ARM64 ; Setup ne consulte plus la release « latest ».
- Ajoute une surveillance quotidienne à 03:00 Europe/Paris des releases tunnel-client, des lignes LTS Node.js et des séries PowerShell stable/LTS.
- Calcule les empreintes des nouvelles archives tunnel téléchargées, les compare au digest GitHub et propose les changements dans une PR sans fusion automatique.
- Signale dans le résumé quotidien les lignes LTS Node.js amont et les versions réellement testées ; l'arbitrage sur Node 26 reste ouvert dans l'issue #38.
- Ne met à jour aucun runtime installé sur un PC ; la confiance du mécanisme de mise à jour manuel reste à décider dans l'issue #39.

## 0.1.16 — 2026-12-06

- Neutralise également les variables de surcharge des autorités TLS utilisateur avant les processus Node/npm/tunnel élevés.
- Copie uniquement l'entrée `tunnel-client.exe` depuis l'archive ZIP et vérifie son SHA-256 avant et après son déplacement dans le runtime protégé.
- Teste les archives ZIP valides, incomplètes et ambiguës ; la CI vérifie les hooks npm avec Node pour rester compatible avec Windows PowerShell 5.1.

## 0.1.15 — 2026-12-06

- Installe le runtime MCP, ses dépendances et le client tunnel dans Program Files avec des ACL protégées.
- Redirige Setup et Start vers les copies protégées après le premier lancement.
- Refuse les moteurs PowerShell et Node.js exécutés depuis des emplacements modifiables par l'utilisateur.
- Protège également les profils et l'état du client tunnel contre les modifications depuis le profil utilisateur.
- Résout Program Files et Windows depuis les dossiers système .NET, sans faire confiance aux variables d'environnement utilisateur.
- Utilise un dossier temporaire protégé pour les téléchargements, extractions et processus Node/npm élevés.
- Contrôle récursivement les arbres chargés, vérifie le SHA-256 du binaire tunnel copié depuis l'archive et désactive les scripts d'installation npm pendant l'installation élevée.
- Neutralise les variables d'environnement Node.js/npm susceptibles de charger du code ou une configuration utilisateur en mode administrateur.
- Documente la confiance explicite acceptée pour le premier Setup et sa limite cryptographique.

## 0.1.14 — 2026-12-06

- Fait exécuter Setup et Start avec la version PowerShell compatible la plus récente déjà installée ; Windows PowerShell 5.1 ne sert que d'amorçage ou de moteur de compatibilité.
- Ajoute des journaux colorés avec heure locale, niveaux, composants et durées, tout en réservant stdout au protocole MCP.
- Ajoute des contrôles CI sur le nouveau module de présentation et l'expurgation des secrets dans les journaux.

## 0.1.13 — 2026-12-05

- Corrige l'arrêt prématuré de Setup en utilisant `npm.cmd` plutôt que `npm.ps1`.
- Permet de relancer Setup pour reconfigurer le tunnel et remplacer la clé runtime.
- Détecte le moteur PowerShell à chaque démarrage, préversions comprises, sans installer de runtime privé.

Version : 1.1.13  
Dernière mise à jour : 2026-12-06 00:02:09 (Europe/Paris)

Ce journal recense les changements notables pour les utilisateurs et les mainteneurs. Il ne remplace pas l'historique Git.

## [0.1.12] - 2026-12-05

### Corrigé

- La matrice CI ne sert plus de liste blanche : Setup accepte toute version PowerShell 7 signée par Microsoft à partir du minimum technique 7.0.0, y compris les versions intermédiaires et les préversions plus récentes après avertissement.
- Validation par CI de PowerShell 7.0.0 comme plancher technique du moteur PowerShell 7, sans le recommander pour un usage réel car cette version n'est plus maintenue.
- Setup détecte les installations PowerShell 7 accessibles et présélectionne la version compatible la plus récente. Il ne propose pas d'installer une LTS plus ancienne lorsqu'une version supérieure est déjà présente.
- Les empreintes SHA-256 épinglées restent obligatoires pour les archives téléchargées, y compris pour les anciennes releases dont l'API GitHub ne fournit pas le champ digest.

## [0.1.11] - 2026-12-05

### Ajouté

- Choix facultatif du moteur MCP pendant Setup : Windows PowerShell 5.1, PowerShell 7.6.6 LTS ou PowerShell 7.7.0 stable.
- Installation portable des versions PowerShell 7 choisies dans le dossier local du projet, avec vérification SHA-256 des archives officielles et de la signature Microsoft du binaire, sans modifier les installations système existantes.
- Détection et réutilisation d'une installation PowerShell 7 déjà présente si sa version figure dans la matrice CI.
- Enregistrement du chemin du moteur choisi dans la configuration locale et sélection explicite au démarrage du serveur MCP.
- Conservation du moteur Windows PowerShell 5.1 pour les anciennes configurations et pour les utilisateurs qui ignorent la recommandation.

### Renforcé

- Matrice CI de compatibilité PowerShell couvrant Windows PowerShell 5.1, PowerShell 7.6.6 LTS et PowerShell 7.7.0 stable.
- Vérification SHA-256 des archives PowerShell 7 téléchargées depuis les releases officielles.
- Tests de configuration du moteur, de compatibilité des anciennes configurations et de rejet d'un exécutable absent ou non signé.
- Version du serveur MCP et du package portée à 0.1.11.

## [0.1.10] - 2026-12-05

### Ajouté

- Verrou exclusif local partagé entre Setup.cmd et Start.cmd pour empêcher les installations concurrentes et les doubles démarrages sous le même profil Windows.
- Vérification automatisée du refus d'une deuxième acquisition et de la libération du verrou.
- Arrêt de l'arbre `tunnel-client` si le lanceur est interrompu avant la fin normale du processus.
- Attente d'une touche à la fin de `Setup.cmd`, avec affichage du résultat et conservation du code de sortie, pour laisser le temps de lire les diagnostics.

### Renforcé

- Tests de terminaison des processus descendants imbriqués et de la limite combinée stdout/stderr.
- Documentation des permissions Platform et de l'association obligatoire au workspace ChatGPT cible.
- Ajout du client runtime OpenAI tunnel-client aux notices tierces (Apache-2.0).

## [0.1.9] - 2026-12-05

### Corrigé

- Maintien de la fenêtre PowerShell élevée ouverte à la fin de `Setup.cmd`, avec attente d'une touche dans le processus qui a réellement exécuté l'installation.
- Retourner une erreur explicite si l'arrêt de l'arbre PowerShell ne peut pas être confirmé, au lieu de laisser l'appel MCP attendre indéfiniment.
- Résoudre explicitement le chemin système de `taskkill.exe` et borner son propre délai d'exécution.

### Renforcé

- Tests de la sortie d'erreur, du répertoire de travail et de la limite de sortie de 4 Mio.
- Test de non-régression d'un échec de terminaison et vérification du nettoyage des processus de test.
- Vérification automatisée sous Node.js 22 et 24.
- Annulation des exécutions CI/CodeQL obsolètes pour une même branche.
- Épinglage des actions GitHub par SHA de commit complet et désactivation de la persistance du jeton checkout.
- Vérification syntaxique récursive des fichiers `.js` et `.mjs`, sans liste de fichiers à maintenir manuellement.
- Documentation des commandes locales PSScriptAnalyzer pour les contributeurs PowerShell.

## [0.1.8] - 2026-12-05

### Corrigé

- Propagation du code de sortie des commandes natives PowerShell vers la réponse MCP.
- Attente de la fin de la demande d'arrêt de l'arbre de processus après timeout ou dépassement de sortie.
- Décodage UTF-8 continu pour préserver les caractères coupés entre plusieurs blocs de sortie.
- Attente du processus élevé et retransmission de son code de sortie dans les lanceurs d'installation et de démarrage.
- Remplacement de l'écriture console directe de la saisie masquée par l'interface de l'hôte PowerShell.

### Renforcé

- Écriture atomique du secret DPAPI et de la configuration locale.
- Nettoyage garanti des fichiers temporaires d'installation.
- Tests de non-régression pour les codes de sortie natifs, l'Unicode et les processus enfants.
- PSScriptAnalyzer 1.25.0 bloque tous les diagnostics Error et Warning sans exception.
- Ajout de CodeQL pour l'analyse JavaScript/TypeScript.
- Ajout de Dependency Review sur les demandes de fusion.
- Vérification quotidienne des dépendances npm et GitHub Actions par Dependabot, sans fusion automatique.
- Conservation de l'audit npm dans la CI.

## [0.1.7] - 2026-12-05

### Ajouté

- Simulations Windows de saisie masquée, DPAPI, configuration, intégrité SHA-256, extraction ZIP et arguments du client de tunnel.
- Tests du protocole MCP stdio avec découverte et appel de l'outil PowerShell.
- Vérification que la clé runtime n'est pas héritée par les processus PowerShell exécutant les scripts.

### Modifié

- Centralisation des opérations Windows dans un module PowerShell.
- Installation des dépendances avec `npm ci`.
- Fiabilisation de la construction des arguments Windows transmis au client de tunnel.

### À vérifier sur une installation réelle

- Autorisation de la clé runtime auprès d'OpenAI.
- Association du tunnel à l'espace de travail ChatGPT attendu.
- Démarrage réel du tunnel depuis le PC cible et disponibilité du serveur dans ChatGPT.

Les versions antérieures ne sont pas détaillées ici afin de ne pas reconstruire des notes de version non vérifiées.
