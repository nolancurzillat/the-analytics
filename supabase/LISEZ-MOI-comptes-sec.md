# Activer « Importer les chiffres de la SEC » (à faire une seule fois)

Le bouton va chercher les comptes officiels des entreprises américaines à la SEC. La SEC ne répond pas directement à un site web : il faut installer un petit relais dans Supabase.

1. Ouvrez votre projet sur supabase.com, menu de gauche **Edge Functions**.
2. Cliquez sur **Deploy a new function**, puis **Via Editor**.
3. Nom de la fonction : **comptes-sec** (exactement).
4. Effacez le code d'exemple, puis collez tout le contenu du fichier `comptes-sec/index.ts` (dans ce dossier). Cliquez sur **Deploy function**.
5. Ouvrez la fonction, onglet **Details** (ou Settings), et **désactivez** l'option **Verify JWT with legacy secret**. Le relais vérifie lui-même que la personne est connectée. Enregistrez.
6. Dans The Analytics, connecté à votre compte, ouvrez une action américaine et cliquez sur **Importer les chiffres de la SEC**.

Les noms des boutons de Supabase peuvent changer légèrement. Le relais ne garde aucune donnée, ne contient aucun secret, et chaque compte est limité à 20 demandes par minute.
