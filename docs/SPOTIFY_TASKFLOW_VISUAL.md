# Spotify Taskflow Visual

Use this when someone asks: "How does the Spotify task actually work?"

## Simple Version

```mermaid
flowchart TB
    A["You type:\nplay Shoot to Thrill on Spotify"]
    B["App understands:\nSpotify playback task\nTrack query: Shoot to Thrill"]
    C{"Can the app find\nan exact Spotify track URI?"}
    D["Exact URI path\nUse Spotify's native controls"]
    E["Fallback path\nSearch inside Spotify by typing"]
    F["Open Spotify"]
    G["Tell Spotify:\nplay spotify:track:..."]
    H["Type in Spotify search:\nShoot to Thrill\nchoose top result"]
    I["Ask Spotify:\nwhat is playing right now?"]
    J{"Does the current song\nmatch the request?"}
    K["Show success:\nSpotify is playing the track"]
    L["Show failure or ask for setup:\npermissions / wrong track / not playing"]

    A --> B --> C
    C -- yes --> D --> F --> G --> I
    C -- no --> E --> F --> H --> I
    I --> J
    J -- yes --> K
    J -- no --> L
```

## More Technical Version

```mermaid
flowchart TB
    Prompt["Prompt\nplay Shoot to Thrill on Spotify"]
    Parse["PlanningPipeline.mediaPlaybackTask\nparse app + track query"]
    SpotifyReady{"Spotify installed\nand AppleScript supported?"}
    DirectURI{"Prompt already has\nspotify:track:* URI?"}
    HasCreds{"Spotify API credentials\nconfigured?"}
    ResolveAPI["SpotifyCatalogResolver\ngets token\ncalls /v1/search\nreturns top track URI"]
    APIResolved{"Track URI resolved?"}
    A11y{"Accessibility permission\ntrusted?"}
    Clarify["Clarification task\nRun disabled"]

    ExactPlan["PreparedTask\nExact track plan"]
    LocalPlan["PreparedTask\nLocal search fallback plan"]

    OpenSpotify["/usr/bin/open -a Spotify"]
    PlayURI["AppleScript to Spotify\nplay track spotify:track:..."]
    LocalSearch["System Events fixed keystrokes\nCmd+L\nCmd+A\ntype query\nDown Arrow\nReturn"]
    Verify["AppleScript currentPlayback\nplayer state\ntrack name\nartist\nURI"]
    Passed{"Verification passed?"}
    Done["Truth Card / success"]
    Failed["Failure message"]

    Prompt --> Parse --> SpotifyReady
    SpotifyReady -- no --> Clarify
    SpotifyReady -- yes --> DirectURI

    DirectURI -- yes --> ExactPlan
    DirectURI -- no --> HasCreds

    HasCreds -- yes --> ResolveAPI --> APIResolved
    APIResolved -- yes --> ExactPlan
    APIResolved -- no --> A11y

    HasCreds -- no --> A11y
    A11y -- no --> Clarify
    A11y -- yes --> LocalPlan

    ExactPlan --> OpenSpotify --> PlayURI --> Verify
    LocalPlan --> OpenSpotify --> LocalSearch --> Verify
    Verify --> Passed
    Passed -- yes --> Done
    Passed -- no --> Failed
```

## Whiteboard Version

```text
play Shoot to Thrill on Spotify
        |
        v
Understand: Spotify + track name
        |
        v
Can we resolve exact track URI?
   |                         |
   yes                       no
   |                         |
   v                         v
AppleScript:             Fixed Spotify search:
play exact URI           Cmd+L, type query, Enter
   |                         |
   +-----------+-------------+
               |
               v
Ask Spotify what is playing
               |
               v
Only say "done" if the track matches
```

## The Confident Explanation

The Spotify task has two lanes.

First, the app tries to get an exact Spotify track URI. If it has one, it uses Spotify's native AppleScript support to tell Spotify directly: play this track. That is not screen clicking.

If it cannot get an exact URI, it falls back to a controlled local search. It opens Spotify, focuses search, types the track name, selects the top result, and presses Return. That fallback uses macOS System Events, so it requires Accessibility permission.

Both lanes end the same way: the app asks Spotify what is currently playing. It checks the player state, track name, artist, and URI. Only then does it report success.

