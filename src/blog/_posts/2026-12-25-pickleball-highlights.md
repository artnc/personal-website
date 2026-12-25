---
description: How I've fully automated downloading, editing, and tagging my pickleball videos
ogimage: /img/pickleball-contact-sheet.jpg
tags: AI Code How-to Linux
title: Automated Pickleball Highlights
---

Both of the pickleball establishments I frequent, [Pickle1](https://pickle1.com/) and [CityPickle](https://www.city-pickle.com/), have camera systems that let you press a button to save a video recording of the last 25 seconds.

It's a slick setup with a few snags: you need to go download your own clips one by one, they usually have background noise from the building's HVAC, and the naive 25-second cutoff means that they almost always include junk footage from before the point begins.

Eventually I got tired of doing all the downloading and editing and tagging by hand, so I automated the entire pipeline:

## Step 1: Find the videos I'm in

Open plays typically get overbooked. I don't want to clutter my computer with other people's games, so I need a way to programmatically determine which games I'm in.

I figure the simplest solution is to wear the same distinctive outfit every time so that AI can easily identify me. [FFmpeg](https://en.wikipedia.org/wiki/FFmpeg) samples four frames from each video that then get sent to a vision model (currently Gemini 3.8 Flash) with the question "is a man with a bright red short-sleeve t-shirt, black shorts, white sneakers, and black hair playing on the main court?"

```bash
ffmpeg -y -v error -i raw.mp4 \
  -vf "fps=$(awk "BEGIN { printf \"%.4f\", 4.5 / ${duration} }"),scale=960:-2,tile=2x2" \
  -frames:v 1 -q:v 4 sheet.jpg
```

![](/img/pickleball-contact-sheet.jpg)

In the contact sheet above, you can see that I'm playing against a guy who's wearing the _opposite_ outfit as me: black t-shirt and red shorts! Gemini kept this particular video because I'm also in it, but it correctly excluded another video that didn't have me in it with the explanation "the male player on court is wearing a black t-shirt with red shorts".

## Step 2: Find the serve

Since the court's physical "Record" button saves the most recent 25 seconds of action, the point that we care about is always the last one shown in the video. Here's how we can trim the video to begin exactly one second before its last serve:

1. **Find every thwack.** FFmpeg applies a high-pass filter to remove HVAC noise and then measures the audio volume every 100ms:

   ```bash
   ffmpeg -v error -i raw.mp4 \
     -af "highpass=f=300,asetnsamples=4800,astats=metadata=1:reset=1,ametadata=print:key=lavfi.astats.Overall.Peak_level:file=-" \
     -f null -
   ```

   We can attribute volume measurements above -20 dB to the [notoriously loud](https://en.wikipedia.org/wiki/Pickleball#Noise_level) sound of a pickleball hitting a paddle. A lull of more than four seconds between two consecutive thwacks probably indicates a dead ball, with the latter thwack corresponding to a serve.

1. **Match the audio and video.** These recordings often include thwacks from neighboring courts' games, so we can't rely on audio cues alone to identify a serve. We give the vision model a downsampled 4 fps video so that it can visually confirm which thwack is actually the main court's serve. While it's at it, the model also comes up with descriptive tags and a one-line summary like "Fast kitchen rally ends in net error".

1. **Zoom in for close calls.** Sometimes there are multiple thwacks in quick succession around the time of what looks like a serve. In those cases we have FFmpeg crop out the sidelines, sample a sequence of 9 higher-res frames that span both thwacks, and ask the vision model whether the ball crossed the net between the two thwacks:

   ```bash
   ffmpeg -y -v error -ss "${grid_start}" -i raw.mp4 -t "${grid_span}" \
     -vf "fps=${fps},crop=iw*0.68:ih:iw*0.16:0,scale=640:-2,drawtext=text='%{pts\:flt\:${grid_start}}':x=8:y=8:fontsize=28:fontcolor=yellow:box=1:boxcolor=black@0.7,tile=3x3" \
     -frames:v 1 -q:v 2 verify.jpg
   ```

   ![](/img/pickleball-serve-grid.jpg)

   In the example above, FFmpeg detected thwacks at 7.11s and 8.77s. Frames 1-3 show my partner idly bouncing the ball against the floor while opposite-outfit guy gets into position. She doesn't actually serve until frames 7-9, which Gemini sees and correctly identifies as my team's serve.

## Step 3: Trim and clean up

Now that we've found the exact serve timestamp, we can have FFmpeg trim the video accordingly and apply `-af highpass=f=120,loudnorm` to remove HVAC noise and normalize volume across clips. FFmpeg also writes Gemini's tags and text summary into the MP4 metadata so that later I can search and filter for those keywords in [Immich](/apps-i-use#immich).

## Step 4: Automate the pipeline

I have an aggressively parallelized Node.js script that scrapes raw footage from the gyms' websites, runs steps 1-3 above on each recording, and spits out fully processed MP4s into a folder on my computer. This folder is incorporated into my Immich as an external library and periodically backed up to Backblaze B2 via [rclone](/apps-i-use#rclone).

My local [Hermes](https://github.com/NousResearch/hermes-agent) agent runs a nightly cron job that checks my inbox for a "new recordings available" email notification and kicks off the Node.js script if it finds one. Upon success, Hermes archives the email and DMs me on [Signal](/apps-i-use#signal).

## Results

Yesterday's Pickle1 session produced 13 raw recordings that amount to 374 MB. My automated pipeline skipped the 3 videos that I didn't appear in and processed the 10 remaining ones. Compared to those 10 originals, the final MP4s are 38% shorter and 60% smaller on disk. The whole run took less than a minute and cost $0.23 in LLM API fees.
