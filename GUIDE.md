# Cabinet : guide d'installation (version 1.20)

## Contenu du dossier

| Élément | Rôle |
|---|---|
| `site/` | Tout le jeu : à mettre en ligne (index.html, icônes, manifest). Déjà configuré avec votre projet Supabase. |
| `1-supabase-setup.sql` | Comptes et sauvegarde (déjà exécuté chez vous). |
| `2-mot-de-passe-oublie.sql` | Mot de passe oublié par e-mail. |
| `3-classement.sql` | Classement du patrimoine et recherche d'amis. |
| `4-annonces.sql` | Annonces de mise à jour affichées sur l'accueil du jeu. |
| `5-profils.sql` | Photo, entreprise, pays et certifications dans les profils des joueurs. |
| `7-amis-et-biens.sql` | Amis, discussion, et biens (voitures, placements) visibles sur le profil. |
| `8-argent-et-messages.sql` | Recevoir les messages des amis et l'argent qu'un ami vous envoie. |
| `6-profils-fiables.sql` | Profils complets pour tous les joueurs, même ceux qui n'ont pas encore mis le jeu à jour. |

## Mettre en ligne et mettre à jour (GitHub + Vercel)

Les fichiers du jeu sont à la racine du dossier : `index.html`, `manifest.webmanifest` et les icônes.

1. **GitHub** : ouvrez votre dépôt, cliquez **Add file > Upload files**, glissez tous les fichiers du zip (ils remplacent les anciens), puis **Commit changes**.
2. **Vercel** redéploie tout seul en une minute, à la même adresse. Rechargez la page deux fois pour voir la nouvelle version.
3. **Supabase (OBLIGATOIRE pour l’argent et les messages)** : SQL Editor → New query → coller **tout** le contenu de `8-argent-et-messages.sql` → Run. Si vous voyez encore « Le serveur n’est pas encore configuré (script SQL non exécuté) », c’est que ce script n’a pas été exécuté (ou a échoué). Relancez-le.
4. Les parties déjà créées continuent : rien n'est perdu.

Les fichiers `.sql` peuvent rester dans le dépôt, ils ne sont pas utilisés par le site.

## Activer l'e-mail « mot de passe oublié » (Brevo, gratuit, 300 e-mails par jour)

1. Créez un compte gratuit sur **brevo.com**.
2. Dans Brevo, ajoutez et **vérifiez** l'adresse expéditrice (par exemple 4rlstudios@gmail.com : Brevo envoie un e-mail de confirmation).
3. Dans Brevo, créez une **clé API** (menu SMTP & API) et copiez-la.
4. Dans Supabase → **Table Editor** → table `app_config` → **Insert row**, deux lignes :
   - `brevo_key` = votre clé API
   - `mail_from` = l'adresse expéditrice vérifiée
5. Test : sur l'écran de connexion, « Mot de passe oublié ? », entrez l'e-mail d'un compte, un code à 6 chiffres arrive (regardez aussi les courriers indésirables).

Si vous voyez « L'envoi d'e-mails n'est pas encore activé », les deux lignes de `app_config` manquent.

## Joueur sans e-mail qui a oublié son mot de passe

Dans Supabase → SQL Editor, lancez (en remplaçant les deux valeurs) :

```
select public.admin_set_password('Nom du joueur', 'nouveauMotDePasse');
```

Puis donnez-lui ce mot de passe provisoire : il pourra le changer dans « Compte et support ».

## Icône

Votre icône est installée (écran d'accueil Android et iPhone, onglet du navigateur). Pour la changer plus tard, envoyez-moi la nouvelle image carrée (1024 x 1024 conseillé).

## Voir vos joueurs

Supabase → Table Editor → `players` : nom, e-mail, patrimoine, dernière sauvegarde. Les mots de passe sont chiffrés.

## Annoncer une mise à jour sur l'accueil (sans renvoyer de fichier)

1. Une seule fois : lancez `4-annonces.sql` dans Supabase (SQL Editor, New query, coller, Run).
2. Pour annoncer quelque chose : Supabase → **Table Editor** → table `announcements` → **Insert row**, remplissez `title` (titre) et `body` (texte), puis enregistrez.
3. Les joueurs voient l'annonce sur l'accueil avec un bouton « Compris » (en quelques minutes, ou à la prochaine ouverture du jeu). Pour la retirer, décochez `active`.

Les changements du jeu lui-même (nouvelles fonctions) demandent de remplacer `index.html` dans GitHub. Chaque nouvelle version contient aussi sa propre fenêtre « ce qui change » sur l'accueil.

## Nouveautés de la version 1.5

- **Recevoir** : les messages des amis arrivent dans l'application Messages (vérification toutes les 20 secondes), et l'argent envoyé arrive sur le compte courant (Amis > Envoyer de l'argent : de 1 000 à 50 000 000 FCFA par envoi, 100 000 000 FCFA par jour, amis seulement).
- **Discussion** : un message plus ancien n'est plus perdu quand vous répondez en même temps.
- **Patrimoine** : 39 voitures, motos et utilitaires.
- **Dossiers** : 40 nouvelles questions, 5 nouveaux calculs, et le seuil de rentabilité (SR = charges fixes divisé par T/MCV).
- **Chrono** : dossiers 20, 30 ou 40 secondes selon le niveau (20 secondes de plus pour un calcul) ; DECOFI 40, 55 ou 70 secondes par question et 8 minutes par rédaction. Temps écoulé = réponse fausse.
- **Anglais** : dans un pays non francophone, le chef, les collègues et les contacts professionnels écrivent en anglais. La famille et les amis restent en français.

## Nouveautés de la version 1.6

Aucun fichier SQL à lancer : remplacez seulement `index.html` dans GitHub (comptes et sauvegardes conservés).

- **Avocats** : une fraude découverte mène devant le juge. Vous choisissez un avocat (niveau 1 à 5, honoraires de 250 000 à 8 000 000 FCFA selon la compétence) ou vous vous défendez seul. Procès perdu : un tiers du patrimoine est saisi ; trois défaites : radiation.
- **Carnet d'adresses** (téléphone) : liste des avocats, avec favoris.
- **Balises** FRAUDE et TRIBUNAL sur les notifications ; les longs messages se font défiler.
- **Maman** demande parfois un gros bien ; messages familiaux et amis plus variés.
- **Grands cabinets** (Deloitte, PwC, EY, KPMG, Mazars, BDO, Grant Thornton, Baker Tilly) : certifications et anglais exigés.
- **Certifications** : 32 au total, en liste déroulante.
- **Début de partie** : simple choix du mode de vie (plus de ville ni de kilomètres).

## Nouveautés de la version 1.16

- **Tutoriel pour les nouveaux** : 14 étapes (semaine et énergie, dossiers, jauges, argent, téléphone, relations, emploi, études, DECOFI, fraudes et avocats, classement, compte, premiers pas). Il s'ouvre tout seul au début d'une nouvelle partie (seulement pour un joueur qui n'a encore traité aucun dossier) et se rouvre avec le bouton « 📖 Tutoriel » de l'accueil ou depuis le menu du compte. L'étape est mémorisée dans la sauvegarde : un joueur qui a terminé ou passé le tutoriel ne le revoit pas sur un autre appareil.
- **Premiers pas** : une liste d'objectifs sur l'accueil (3 dossiers, 3 semaines, 12 % de compétence, test d'anglais, compte en ligne), masquable.
- **Classement** : 🥇 or pour le 1er, 🥈 argent pour le 2e, 🥉 bronze pour le 3e, avec un podium en haut de la liste et des lignes colorées. Rien à changer côté Supabase.

## Nouveautés de la version 1.20

- **Écran de connexion** : « Nouveau parcours » / « Se connecter », splash plus clair (Mon Expert).
- **Interface** : police system-ui (moderne, lisible), cadres arrondis avec ombre douce (effet bulle), couleurs adoucies.
- **Carrière** : postes supplémentaires (Chef comptable, Directeur des affaires financières) et historique type LinkedIn.
- **Cabinets internationaux** : exigences relevées pour les Big 4 et réseaux (France, Canada, Suisse…).
- **Effet argent** : montants exacts affichés (+ / −) et son plus doux.
- **Tatouages** : 6 nouveaux motifs plus réalistes.

## Nouveautés de la version 1.20

- **Postes réels** : Stagiaire comptable, Assistant comptable, Comptable, Comptable spécialisé, Comptable senior, Chef comptable, Expert-comptable stagiaire, Expert-comptable diplômé, Associé / Directeur de cabinet, Directeur financier (DAF).
- **Parcours** : historique daté (semaines) à chaque changement de poste ou d’entreprise, style LinkedIn.
- **Login** : fond dégradé violet (inspiration montagne), carte semi-transparente, boutons arrondis.
- **Interface** : éléments plus « jeu » (bulles, ombres, badges).
- **Classement / organigramme** : affichent le vrai grade, plus seulement « expert-comptable diplômé ».

## Nouveautés de la version 1.21

- **Interface** : couleurs de tout le jeu alignées sur l’écran de connexion (tons violets, accent #6b3fa0).
- **Famille plus réaliste** :
  - Couple uniquement sexe opposé, seuil relevé à 80 %.
  - Mariage obligatoire avant enfant (coût 250 000 FCFA, relation ≥ 90 %).
  - Cooldown de 40 semaines entre deux naissances.
  - Réactions des contacts (famille + amis) au couple, mariage et naissance.
- **Big 4 et grands cabinets internationaux** : exigences nettement plus élevées (rq, salaire, sévérité).
- **Écoles** : listes réelles pour la Côte d’Ivoire (maternelle, primaire, collège, lycée, universités publiques et privées) + génération de noms réalistes et prix plus élevés pour les autres pays. Les frais de scolarité s’ajoutent aux charges familiales quand l’enfant est inscrit.
- **Profil & multi-pays** : bases posées pour les cabinets et maisons multi-pays (affichage profil public déroulant à venir).
- **Tutoriel** : évolue avec les mises à jour (nouvelle entrée 1.21).
