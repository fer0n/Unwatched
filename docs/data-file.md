# Data file

The Shortcuts actions **Export Data** and **Import Data** read and write a JSON file, so other apps can sync with Unwatched, e.g. through a shared folder. **Import Data** also takes OPML files.

```json
{
  "format": "unwatched-data",
  "version": 1,
  "date": "2026-12-24T10:00:00.000Z",
  "subscriptions": [
    { "type": "youtube", "title": "A Channel", "channelId": "UC…", "subscribed": true, "exported": { "subscribed": true } },
    { "type": "podcast", "title": "A Podcast", "feedUrl": "https://example.com/feed.xml", "subscribed": true, "exported": { "subscribed": true } }
  ],
  "media": [
    {
      "id": "dQw4w9WgXcQ",
      "type": "youtube",
      "title": "A Video",
      "duration": 212,
      "list": "queue",
      "position": 42.5,
      "exported": { "list": "queue", "position": 42.5 }
    }
  ]
}
```

## Syncing

1. Export from Unwatched as JSON.
2. Change the fields you want to change. Leave `date` and `exported` as they are: the import uses them to tell your changes from those made in Unwatched in the meantime. Where both changed, Unwatched wins, except for the cases below.
3. Import the file. Entries you didn't change can stay in the file or be left out.
4. Export again before the next round. Importing the same file twice changes nothing, but an old file can bring back an old position.

Anything missing from the file stays as it is in Unwatched. Removing something has to be explicit, see below.

## Top level

| Field | |
| --- | --- |
| `format` | Required, `unwatched-data` |
| `version` | Required, `1` |
| `date` | Required, when the file was exported |
| `subscriptions`, `media` | Optional lists |

Dates are ISO 8601 with a time zone, times are in seconds.

## Subscriptions

| Field | |
| --- | --- |
| `type` | Required, `youtube` or `podcast` |
| `channelId`, `playlistId` | One of them for YouTube. With a `playlistId` it's the playlist that is subscribed to |
| `feedUrl` | Required for podcasts |
| `subscribed` | `false` unsubscribes, unless it was subscribed to after `date` |
| `exported` | `subscribed` at the time of the export. Unchanged subscriptions are only added to a library without any, as they were unsubscribed from otherwise |

## Media

| Field | |
| --- | --- |
| `id` | Required. The YouTube video id, or for an episode `pod-` and the first 24 characters of the lowercase hex SHA-1 of its RSS `guid` (for private feeds, of `private`, a line feed and the `guid`) |
| `type` | `youtube` or `podcast`, otherwise told by the `id` |
| `title` | See below for new media |
| `list` | `queue`, `inbox`, or `none` to remove it from both. Ignored if it was moved, cleared or watched in Unwatched after `date` |
| `position` | Playback position. If it changed on both sides, the further one wins |
| `watched`, `watchedDate` | Marking something as watched also takes it out of the queue and inbox, unless you change `list` as well. Something that was watched before needs a `watchedDate` at least 12 hours later to count again. `"watched": false` removes it from the history, unless it was watched again after `date` |
| `bookmarked`, `bookmarkedDate` | `"bookmarked": false` removes the bookmark, unless it was added after `date` |
| `exported` | `list`, `position`, `watchedDate` and `bookmarkedDate` at the time of the export |

Media in the queue comes first and in order. The import adds new entries to the end of the queue and doesn't reorder existing ones. The media that is playing during an import is left alone.

To add media Unwatched doesn't know yet, a YouTube video only needs its `id`; with a `title` nothing has to be looked up. An episode needs `title` and `mediaUrl`, and should have the `feedUrl` of its show. `url`, `thumbnailUrl`, `channelTitle`, `channelId`, `publishedDate` and `duration` are optional and only used for new media.
