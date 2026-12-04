# Karma

> **Karmaṇy-evādhikāras te mā phaleṣhu kadāchana**
> You have a right to your actions, never to their fruits. — *Bhagavad Gita 2.47*
>
> *Focus on the action. Trust the process. Let go of the outcome.*

Karma is a calm productivity app — tasks with priorities, habits with goals and streaks, a focus timer, a calendar and gentle statistics — in two forms that share one design language:

| | Folder | Stack |
|---|---|---|
| **iPhone & Mac** | [`apple/`](apple/) | Swift 6 · SwiftUI · SwiftData + CloudKit · WidgetKit · App Intents · Live Activities |
| **Web** (desktop, tablet, mobile) | [`web/`](web/) | React 19 · TypeScript · Vite · Recharts · localStorage |

## Web

```bash
cd web
npm install
npm run dev      # http://localhost:5173
npm run build    # static site in web/dist
```

Data is saved in the browser (localStorage). Export / import a JSON backup from **Settings › Data**. The web app does not sync with the iCloud data of the native apps.

Deploy on Vercel with **Root Directory = `web`** (framework preset: Vite).

## iPhone & Mac

Open `apple/Steady.xcodeproj` in Xcode 26+, pick the **Steady** scheme and run on an iPhone simulator or *My Mac*. See [`apple/README.md`](apple/README.md) for signing, iCloud and widget setup.
