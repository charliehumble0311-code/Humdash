# HumDash — going live

The game is one file: `index.html`. It runs on any static web host.
Online features (leaderboards, cloud save, level reports, player names) use Supabase when the game is hosted outside claude.ai.
If `SB_CFG` is left blank the game still works fully, just on-device only.

## 1. Database (Supabase, free tier) — about 10 minutes
1. Create an account and a new project at supabase.com. Pick the region nearest your players.
2. **Authentication → Sign In / Providers →** turn on **Allow anonymous sign-ins**. Every device gets its own private player id; no email needed.
3. **SQL Editor → New query →** paste all of `supabase.sql` → **Run**. It is safe to run again.
4. **Project Settings → API:** copy the **Project URL** and the **anon public** key.
5. In `index.html`, find `const SB_CFG={url:'',key:''};` and fill both in.
   The anon key is designed to be public; the row-level security in `supabase.sql` stops players touching each other's data.

## 2. Hosting — pick one
- **GitHub Pages (free):** a public repo with `index.html` at the root → Settings → Pages → deploy from branch `main` → your game is at `https://<user>.github.io/<repo>/`.
- **itch.io (free, built-in audience):** new project → Kind: HTML → upload a zip containing `index.html` → tick "This file will be played in the browser" → viewport 800×450, enable fullscreen button and mobile friendly.
- **Netlify / Cloudflare Pages:** drag the folder in. Gives you a custom domain easily.
- **Game portals (CrazyGames, Poki):** apply with the itch.io or GitHub Pages link. They may ask you to add their SDK for ads.

## 3. Before you announce it
- Search the name "HumDash" for existing games/trademarks.
- Add a short privacy note (the game stores a random player id, chosen name, scores, save data and level reports; no email).
- Play it on a real phone from the live URL: sound, rotate prompt, fullscreen, leaderboards.

## Player names
- On their first visit each player must pick a name (3-16 letters/numbers). It is permanent: the database refuses any change.
- Names are unique, ignoring capitals.
- To remove an offensive name: Supabase → Table Editor → `profiles` → delete the row. That player is asked for a new name on their next visit.

## Playing on more than one device
- The in-game SAVE CODE (Settings → SAVE CODE, or SAVE / RESTORE on the menu) carries the player's progress **and** a private link key.
- Pasting it on another device (the name box has an "I HAVE A SAVE CODE" button) links that device to the same player: same name, same leaderboard entries, same cloud save. Both devices keep working.
- The code is shown with a warning to keep it private, because anyone holding it can play as that player.
- To cut off a leaked code: delete the player's row in `link_keys` (a new key is made next time they open SAVE CODE) and their rows in `devices`.

## Reading feedback
Supabase → SQL Editor:
```sql
select owner, data->'r' as reports, updated_at from docs where path like 'fb/%' order by updated_at desc limit 50;
select count(*) from profiles;   -- players
```

## Limits to know
- A player's identity lives in their browser. If they clear site data without keeping their SAVE CODE, they come back as a new player and must pick a new name (the old name stays reserved).
- Leaderboards load up to 1,000 players' boards per poll (every 30 s). Fine for launch; past that it needs a server-side top-10 query.
- Anyone can make a new anonymous account per device, so scores are checked in the game for impossible values but are not cheat-proof.
