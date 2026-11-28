# rm2-companion
<img src="docs/images/home-widgets.jpg" width="100%" alt="Home screen widgets: weather, calendar, to-do list, saved replies and weekly review" />


An AI Chat button, home screen widgets and a dashboard sleep screen for the **reMarkable 2**, built on [XOVI](https://github.com/asivery/rm-xovi-extensions).

## Disclaimer

> [!WARNING]
> **Release v0.2.0 has not been tried on any tablet.** Its new parts (OpenAI and OpenRouter, the key question in the installer, installing on untested software, and the reworked Settings page) were tested on a computer only. No request has been sent to OpenAI or OpenRouter with it. The last release tried on a reMarkable 2 is [v0.1.1](../../releases/tag/v0.1.1).

> **This was tested on one reMarkable 2 only. Use it at your own risk.**
>
> - It is **unofficial**: not made, endorsed or supported by reMarkable AS.
> - It changes how your tablet's interface runs, as the `root` user, and comes with **no warranty**. You may have to recover your tablet, and you could lose data. Using it may affect your support or warranty with reMarkable.
> - **Only the reMarkable 2.** It is not for the reMarkable 1, Paper Pro, Paper Pro Move or Paper Pure.
> - Two software versions were checked, **to different depths**:

| Software | What was tested | Can you install it? |
|---|---|---|
| **3.30.0.109** | Installed and used on a real reMarkable 2 | Yes |
| **3.29.1.0** | **Checked on a computer only.** The four interface mods fit its interface files. It was **never installed or run** on a tablet, and page capture is untested there | Only if you [accept the risk](#untested-software-versions) |

Any other version is untested. The installer continues only if you [accept the risk](#untested-software-versions).

Earlier releases (up to v0.1.1) were installed on that tablet with the [commands](#c-with-commands) and the [easy installer](#a-easy-installer), and their features were reported working. How far each part has been tried:

| Part | Tried on a tablet? |
|---|---|
| [Easy installer](#a-easy-installer) on Windows (v0.1.0) | **Yes, once**, on a tablet that already had XOVI. Adding XOVI to a tablet without it: computer only |
| [Uninstaller](#uninstall-and-recovery), run from Windows | **Yes, once**: it removed the additions and automatic start, and kept XOVI and the settings. Removing an XOVI that the installer added: computer only |
| Easy installer on **Mac and Linux**, and **Start after restart** | Not yet: tested on a computer with stand-ins |
| Installing [with reManager](#b-with-remanager) | **Never**: written from reManager's own guide |
| [Automatic start](#automatic-start-optional) | **Yes, once** with the current script: after a restart the additions came back and the start was confirmed five minutes later |
| The message shown when the page cannot be copied | Not yet |
| New in v0.2.0: OpenAI, OpenRouter, the key question, [untested software](#untested-software-versions) | **Not yet**: tested on a computer only |

## Screenshots

Photos of the test tablet. The weather city and the end of the API key are covered. Tap a photo to see it larger.

<table>
<tr>
<td width="50%" align="center" valign="top"><a href="docs/images/notebook-page.jpg"><img src="docs/images/notebook-page.jpg" alt="A handwritten page" width="100%"></a><br>A handwritten page</td>
<td width="50%" align="center" valign="top"><a href="docs/images/ai-chat-summarize.jpg"><img src="docs/images/ai-chat-summarize.jpg" alt="AI Chat summarizing that page" width="100%"></a><br>AI Chat summarizing that page</td>
</tr>
</table>

<table>
<tr>
<td width="50%" align="center" valign="top"><a href="docs/images/notebook-sketch.jpg"><img src="docs/images/notebook-sketch.jpg" alt="A sketch on a page" width="100%"></a><br>A sketch on a page</td>
<td width="50%" align="center" valign="top"><a href="docs/images/ai-chat-selected-part.jpg"><img src="docs/images/ai-chat-selected-part.jpg" alt="Asking about the selected sketch only" width="100%"></a><br>Asking about the selected sketch only</td>
</tr>
</table>

<table>
<tr>
<td width="33%" align="center" valign="top"><a href="docs/images/todo-list.jpg"><img src="docs/images/todo-list.jpg" alt="To-do list" width="100%"></a><br>To-do list</td>
<td width="33%" align="center" valign="top"><a href="docs/images/sleep-dashboard.jpg"><img src="docs/images/sleep-dashboard.jpg" alt="Sleep screen dashboard" width="100%"></a><br>Sleep screen dashboard</td>
<td width="33%" align="center" valign="top"><a href="docs/images/settings.jpg"><img src="docs/images/settings.jpg" alt="Settings &gt; AI Chat" width="100%"></a><br>Settings &gt; AI Chat</td>
</tr>
</table>

## What you get

- **AI Chat** on the document toolbar: type a question, follow up, include the page you are looking at, or use **Summarize**, **Translate**, **Transcribe** and **Find tasks**. Found tasks can be added to the to-do list.
- **Select part:** draw a box on the page and send only that part. The window shows the picture it will send.
- **Saved replies:** tap **Save** under a reply and read it later from the home screen (up to 100).
- **Home widgets** above your notes: weather, a calendar with week numbers and appointments, and a to-do list.
- **Weekly review:** your finished and open tasks and the appointments around this week, with an AI summary only if you ask for one.
- **Calendars** from Google, Outlook or another private `.ics` link, read only, up to three.
- **Dashboard sleep screen** with the date, weather, appointments and tasks.
- **Settings > AI Chat** for the AI service, API key, model, city, calendars and translation language.

The AI features use **your own key** for one of three services. The widgets and to-do list work without one.

| Service | Cost | Models offered | Get a key |
|---|---|---|---|
| Google Gemini | Free tier (see [terms](#ai-service-terms)) | Gemini Flash models | [Google AI Studio](https://aistudio.google.com/apikey) |
| OpenAI | **Paid** | `gpt-6-luna` (default), `gpt-6.1-terra`, `gpt-6.2-sol` | [OpenAI](https://platform.openai.com/api-keys) |
| OpenRouter | Free models, or paid | `openrouter/free`, or one you name | [OpenRouter](https://openrouter.ai/keys) |

## Install

Pick **one** method:

| Method | For | Steps |
|---|---|---|
| [A. Easy installer](#a-easy-installer) | Most people: double-click, then type the tablet's password | 1 file |
| [B. With reManager](#b-with-remanager) | People who prefer an app | App, upload, one command |
| [C. With commands](#c-with-commands) | People comfortable with a terminal | 4 steps |

### Before you install

You need a reMarkable 2 on software **3.30.0.109** (the only tested version, see [other versions](#untested-software-versions)), a computer, the tablet's USB cable, and, for the AI features, an API key from Google, OpenAI or OpenRouter (read the [terms](#ai-service-terms) first).

1. **Back up your notebooks.** Check that they are synced, or export the ones you cannot lose.
2. Turn off automatic software updates, so that the version does not change under you. See reMarkable's [update instructions](https://support.remarkable.com/articles/Knowledge/How-to-update-your-reMarkable).
3. Find the tablet's password under **Settings > Help > Copyright and licenses**, below "GPLv3 Compliance". Keep it private.
4. Read how to [uninstall and recover](#uninstall-and-recovery).

### A. Easy installer

1. Download `rm2-companion-easy.zip` from this project's [Releases](../../releases) page.
2. **Unzip it.** On Windows, right-click it and choose **Extract All**.
3. Connect the tablet with its USB cable, wake it, and close any open notebook.
4. Start the installer:
   - **Windows:** double-click **Windows - Install**.
   - **Mac:** double-click **Mac - Install.command**. If macOS blocks it, open System Settings > Privacy & Security and choose **Open Anyway**.
   - **Linux:** in a terminal in the folder, run `bash files/installer.sh install`.
5. Type `YES`.
6. Choose your AI service (`1` Google, `2` OpenAI, `3` OpenRouter) and paste your API key. It stays hidden as you paste. Press Enter to skip and add it on the tablet later.
7. Type the tablet's password (nothing appears while you type). If the tablet asks for your passcode, enter it on the tablet.
8. Wait for **Finished**, then [set up the tablet](#set-up-and-check).

Windows may warn you about a file from the internet. Continue only if you downloaded it from this project's page.

**What it does:** your computer downloads XOVI v19-23052026 from its official release and checks it, then sends everything over one SSH connection. Your key, if you gave one, goes only to your tablet, inside the same encrypted connection. The tablet is checked first: another model is refused, and on [untested software](#untested-software-versions) nothing is changed unless you accept the risk. It installs XOVI if it is missing (an existing one is kept), builds XOVI's lookup table, installs rm2-companion and restarts the interface. If a step fails while the interface is stopped, it brings the standard interface back. It never turns on automatic start. On the first connection it accepts the tablet's SSH identity without asking. It is a script: you can read it in [easy-install](easy-install/).

### B. With reManager

[reManager](https://github.com/rmitchellscott/reManager) is a separate community app that installs mods through the Vellum package manager. rm2-companion is **not in its catalogue**, so you install XOVI with it and add this project with its File Browser and Terminal.

> **This method has not been tried.** Do not use it if XOVI is already on your tablet from method A or C: mixing the two can break it, and purging XOVI in Vellum deletes the whole `xovi` folder.

1. Install reManager from its page. Connect with the address `10.11.99.1` and your tablet's password.
2. Accept its offer to set up Vellum.
3. On the **System** tab, check that the software is **3.30.0.109** and switch **Automatic OS updates** off.
4. On the **Mods** tab, under **Discover**, add **qt-resource-rebuilder** and press **Apply**. Let it build the hashtable when it asks.
5. Download `rm2-companion.tar.gz` from this project's [Releases](../../releases). In reManager's **File Browser** (under the System tab), open `/home/root` and **Upload** the file.
6. Open reManager's **Terminal** and run:

```sh
cd /home/root && tar -xzf rm2-companion.tar.gz && bash rm2-companion/install.sh
```

7. Close any open notebook. Under **System > Status > Mods**, start or restart the mods. Then [set up the tablet](#set-up-and-check).

After a reboot, start the mods again from the same place.

### C. With commands

The commands are typed on your computer and work in Windows PowerShell and in the macOS or Linux terminal. `10.11.99.1` is the tablet's address over USB.

#### C1. Connect

```sh
ssh root@10.11.99.1 "grep IMG_VERSION /etc/os-release"
```

Answer `yes` to the first-time question and type the password. The reply should show `3.30.0.109`. If it shows anything else, read [untested software](#untested-software-versions) before going on. You will be asked for the password at each step; to avoid that, [set up an SSH key](https://remarkable.guide/guide/access/ssh.html).

#### C2. Install XOVI

XOVI loads the additions. It is a separate project, so read [its instructions and warnings](https://github.com/asivery/rm-xovi-extensions). If XOVI with `qt-resource-rebuilder` is already installed, go to the third command.

Download `xovi-arm32.tar.gz` from XOVI release [v19-23052026](https://github.com/asivery/rm-xovi-extensions/releases/tag/v19-23052026), the one tested here. Its SHA-256 is `9aa00537ad41e9be0c3151992bfc25106465318cf5bb4c41cf59b3ddd4866377`. In the folder holding the file:

```sh
scp xovi-arm32.tar.gz root@10.11.99.1:/tmp/xovi.tar.gz
```

```sh
ssh root@10.11.99.1 "tar -xzf /tmp/xovi.tar.gz -C /home/root"
```

Then build the lookup table that the mods need:

```sh
ssh -t root@10.11.99.1 /home/root/xovi/rebuild_hashtable
```

Press Enter when asked, and enter your passcode on the tablet if it asks for one. Wait for `Hashtable rebuilt`. The tablet's screen does not respond normally until step C4, or until you restart it.

#### C3. Install rm2-companion

Download `rm2-companion.tar.gz` and `rm2-companion.tar.gz.sha256` from this project's [Releases](../../releases) page. Check the download: the number printed must match the one in the `.sha256` file.

| System | Command |
|---|---|
| Windows | `Get-FileHash rm2-companion.tar.gz` |
| macOS | `shasum -a 256 rm2-companion.tar.gz` |
| Linux | `sha256sum rm2-companion.tar.gz` |

```sh
scp rm2-companion.tar.gz root@10.11.99.1:/home/root/
```

```sh
ssh root@10.11.99.1 "tar -xzf rm2-companion.tar.gz && bash rm2-companion/install.sh"
```

On untested software only, add `--force-version` after `install.sh`.

The installer checks the model, the software version, XOVI, the lookup table, the files and the free space. If a check fails it says why and changes nothing. It keeps a copy of any file it replaces, and it does not restart the interface.

#### C4. Start

Close any open notebook, then:

```sh
ssh root@10.11.99.1 /home/root/xovi/start
```

The interface restarts with the additions. Enter your passcode if asked. Then set up the tablet.

### Set up and check

On the tablet, open **Settings > AI Chat**:

1. Under **AI service**, choose Google, OpenAI or OpenRouter. Unless the installer saved your key, enter your **API key** and tap **Save key**. Each service keeps its own key.
2. Enter your **City** for the weather and the local time.
3. Optional: add **calendar links**, and choose the translation language and model.
4. Check the two switches. **Dashboard on the sleep screen is on by default**, so your appointments and tasks are visible to anyone who sees the sleeping tablet. **Let the AI see my calendar** is off by default.

Then check:

- **My files** (top level, upright) shows the weather, calendar and to-do widgets.
- Inside a notebook, the opened toolbar has a new button with a notebook and sparkles. Tap it for AI Chat.
- Put the tablet to sleep to see the dashboard.

## Everyday use

XOVI does not survive a restart: **after each reboot the tablet is standard again**. Bring the additions back with **Start after restart** (easy installer), by starting the mods in reManager, or with the command in step C4. To go back to the standard interface without rebooting:

```sh
ssh root@10.11.99.1 /home/root/xovi/stock
```

Never edit the interface's own startup file to load XOVI. XOVI's author warns that this leads to a tablet that restarts in a loop and needs manual recovery.

**Another OpenRouter model.** Settings offers the free router. To use a particular model, which may cost money, name it from your computer:

```sh
ssh root@10.11.99.1 /home/root/ai/aihelper use openrouter maker/model-name
```

**Calendar links.** Google Calendar calls it the "Secret address in iCal format". In Outlook, publish the calendar and copy the ICS link. To paste a long link from your computer instead of typing it:

```sh
ssh -t root@10.11.99.1 /home/root/ai/aihelper add-calendar
```

Appointments are read from 45 days back to 180 days ahead and refreshed every 15 minutes.

**When the sleep screen is updated:**

- every 10 minutes while the tablet is awake, and after you change settings or the to-do list;
- within seconds of waking, with the new date first if needed, then weather and appointments once Wi-Fi is back;
- when midnight or noon passes (in your city's time) while the tablet is awake, with weather and appointments fetched again.

**Nothing is updated while the tablet is asleep.** The sleeping screen shows the last drawing, so after a night asleep it still shows the day before until you wake the tablet, wait a moment and let it sleep again. The line at the bottom says when it was drawn.

## Automatic start (optional)

It is **off unless you turn it on**. XOVI's author writes: "DO NOT attempt to set up XOVI to start automatically on boot", and recommends a separate starter such as [xovi-tripletap](https://github.com/rmitchellscott/xovi-tripletap) (start with a triple press of the power button; not tested with this project).

If you accept the risk of a tablet that restarts repeatedly:

```sh
ssh root@10.11.99.1 bash /home/root/ai/package/autostart/autostart.sh install
```

About 60 seconds after a reboot the interface then restarts with the additions. It does not edit the interface's startup file. Safeguards:

- It starts only on a listed software version, with no update waiting to be confirmed.
- An attempt counts as successful after 5 healthy minutes. If the tablet reboots or the interface crashes before that, the next boot stays standard. Two such attempts in a row switch autostart off.
- A crash during those 5 minutes returns the tablet to the standard interface.

A fault that appears later is **not** caught. To turn it off:

```sh
ssh root@10.11.99.1 /home/root/xovi-autostart/autostart.sh off
```

Use `on`, `status` or `uninstall` in place of `off` as needed. If the tablet keeps restarting, leave USB connected and repeat the `off` command while it boots.

## Troubleshooting

| What you see | What to do |
|---|---|
| The easy installer cannot connect | Check the cable, wake the tablet, and type the password exactly. After a software update, run `ssh-keygen -R 10.11.99.1` |
| `XOVI's preparation did not finish` | Run Install again and enter your passcode on the tablet when it asks |
| `Not installed: software ... is not supported` | Your version is untested. Wait for a release that lists it, or read [untested software](#untested-software-versions) |
| `Not installed: XOVI is not installed` or `... qt-resource-rebuilder is missing` | Do step C2 |
| `Not installed: the lookup table is missing` | Run the third command in step C2 |
| `Not installed: the release files are incomplete or damaged` | Download and copy the archive again |
| No new button or widgets after starting | Rebuild the lookup table and start again. Remove other mods that change the same screens. See the log command below |
| "The AI helper isn't running" or "needs the AI helper" | Run `/home/root/xovi/start` again. Check `systemctl status ai-helper` on the tablet |
| "... rejected the request" | Check that the API key in Settings > AI Chat belongs to the chosen service |
| "No model is open to you" (OpenRouter) | Check your [OpenRouter privacy settings](https://openrouter.ai/settings/privacy) and the model name |
| "... has no credit" or "rate or spending limit" | Check your account with that service |
| "The free limit has been reached" | Try later, or choose another model |
| A message about the screen layout in AI Chat | Page capture does not fit your software. Questions without the page still work |
| SSH warns that the host identification changed, for example after an update | Run `ssh-keygen -R 10.11.99.1` on your computer, then connect again |
| The interface misbehaves | Restart the tablet. With automatic start off, it comes back standard |

To see what XOVI reported when loading the mods:

```sh
ssh root@10.11.99.1 "journalctl -u xochitl -b --no-pager | grep -i qmldiff | tail -n 20"
```

When reporting a problem, **never post** your password, API key or calendar links, and check logs and screenshots for private content first.

## Uninstall and recovery

**If something went wrong**, try these in order:

1. **Restart the tablet** (hold the power button). Unless you turned on automatic start, it comes back with the standard interface.
2. **Uninstall.** Connect the tablet and close any open notebook, then use one of:
   - Easy installer: **Windows - Uninstall**, **Mac - Uninstall.command**, or `bash files/installer.sh uninstall`. It works however you installed, also after a failed installation.
   - Commands: `ssh root@10.11.99.1 bash /home/root/ai/package/uninstall.sh`. If that file is missing because the installation stopped early, use `bash /home/root/rm2-companion/uninstall.sh` in its place.
3. If the tablet **keeps restarting** (possible only with automatic start), leave USB connected and repeat the [off command](#automatic-start-optional) while it boots.
4. If it still cannot be used, follow reMarkable's recovery instructions or contact their support.

The uninstaller:

- removes the automatic start;
- returns to the standard interface;
- removes the mods, the helper and the sleep dashboard;
- removes XOVI **only** if the easy installer added it and nothing else uses it;
- **keeps** your settings, API key, to-do list and saved replies in `/home/root/ai`, unless you type `DELETE` when the easy installer asks, or add `--purge` to the command.

It does not touch your notebooks, and does not switch automatic updates back on.

## After a reMarkable software update

The additions do not load on a version they were not installed for. This is deliberate. The safest course is to wait for a release that lists your version, then install it. An update is expected to remove the automatic start, so install it again if you want it.

## Untested software versions

> [!CAUTION]
> This is **entirely at your own risk**. Nobody has run the additions on your version. Screens may be broken or blank, the tablet may restart repeatedly, and in the worst case it may need recovery. Back up your notebooks first.

- **Easy installer:** it shows a warning and continues only if you type `I ACCEPT THE RISK`. It then asks for the tablet password a second time.
- **Commands:** run `bash rm2-companion/install.sh --force-version`.

What this does and does not protect:

- Only the **software version** check is skipped. Other reMarkable models are still refused.
- The installed copies of the mods are renamed to your version. A mod may then fail to apply, or apply and misbehave. XOVI itself may need a newer release first.
- The easy installer watches the interface for one minute after starting it. If it sees a crash or a loading error, it removes the additions and keeps your settings. **It cannot see every fault**, and the commands do no watching at all.
- **Automatic start does not run** on an untested version, so restarting the tablet brings back the standard interface.
- **Start after restart** works only for the exact version you accepted.
- Page capture checks the screen memory and refuses to send it if the layout looks wrong.

Please report what works or fails, without any private content.

## Privacy and security

What leaves the tablet:

| To | What |
|---|---|
| The AI service you chose (Google, OpenAI or OpenRouter and the model's provider) | Your questions, with the date and the weather for your city. The page image only when you choose **Include page** or press one of the four page buttons; only the selected part if you selected one. Your to-do list when you press **Summarize with AI** in the weekly review. Appointments only if you turn on letting the AI see your calendar. |
| Open-Meteo | Your city name and its coordinates |
| Your calendar provider | A request for your calendar link |

- Opening AI Chat copies the screen into the tablet's memory so that it can be included. The copy is dropped when you close the window, and is usable for up to 15 minutes.
- The conversation stays in the tablet's memory when you close the window, also across notebooks, until you press **New chat** or the interface stops. The last six answered exchanges are sent again with a follow-up (also after you change service), so press **New chat** before an unrelated question.
- The API keys (`/home/root/ai/.env`), calendar links (`config.json`), to-do list (`todo.json`) and saved replies (`saved.json`) are stored **as readable text**. A calendar link gives read access to that calendar. The to-do list and saved replies are not synced or backed up by reMarkable.
- The helper listens only on the tablet itself (`127.0.0.1:8765`) and has no password, so any program running on the tablet can use it.
- All of this runs as `root`. Read the code before trusting it.

## AI service terms

You are bound by the terms of the service whose key you use.

**Google** ([Gemini API Additional Terms](https://ai.google.dev/gemini-api/terms)). The Google models offered had a free tier when this was written.

- The terms say that only **Paid Services** may be used when offering an application to users in the **European Economic Area, Switzerland or the United Kingdom**. If you are there, use a key from a project with billing enabled, which may cost money.
- Elsewhere, Google may use what you send on the free tier to improve its products. For users in those regions the terms apply the paid-service data rules instead.

**OpenAI** ([terms](https://openai.com/policies/)). Every request is charged to your account. The helper asks OpenAI not to store responses; OpenAI's own retention and data rules still apply.

**OpenRouter** ([terms](https://openrouter.ai/terms)). The free router picks a free model at random, and **free models may log what you send and train on it**. Do not send private pages through them. Free use has request limits. Models you name yourself may cost money.

A failed request to a Google or free OpenRouter model is retried with another free choice. A paid model is never swapped or retried.

Terms, models and prices change; check them yourself.

## Known limits

- The screen copy reads the interface's memory and depends on the software version. If the layout is not as expected it reports an error instead of sending anything.
- The home widgets show only at the top level of **My files**, with the tablet upright.
- The tablet has no Arabic font, so Arabic text shows as empty boxes on the sleep screen.
- The interface of the additions is in English.
- Other XOVI mods that change the same screens may clash.

## For developers

| Folder | Contents |
|---|---|
| `easy-install/` | The double-click installer for Windows, macOS and Linux |
| `mods/` | The four interface mods, in hashed form |
| `helper/` | The helper program (Rust) that talks to the AI services, Open-Meteo and calendars |
| `tablet/` | Installer, uninstaller, start and stop scripts, automatic start |
| `tools/` | Build, test and version check scripts |

### Building

Needs Docker and a bash shell (Git Bash works on Windows). The first run downloads the Rust libraries and a compiler.

```sh
bash tools/build-helper.sh     # tests and compiles the helper
bash tools/make-release.sh     # makes release/rm2-companion.tar.gz and -easy.zip (needs Python 3)
```

Tests for the scripts, run from the project folder in bash:

```sh
docker run --rm -v "$PWD:/repo:ro" rust:1-bookworm bash /repo/tools/test-install.sh
docker run --rm -v "$PWD:/repo:ro" rust:1-bookworm bash /repo/tools/test-autostart.sh
docker run --rm -v "$PWD:/repo:ro" rust:1-bookworm bash /repo/tools/test-easy-install.sh
```

### Changing the mods

The files in `mods/` are "hashed": reMarkable's internal names are replaced by numbers. To read or change them you need the lookup table from your own tablet (`/home/root/xovi/exthome/qt-resource-rebuilder/hashtab`). Do not commit it.

1. Copy `mods/*.qmd` into a folder named `readable/` and run `qmldiff hash-diffs HASHTAB readable/*.qmd -r` ([qmldiff](https://github.com/asivery/qmldiff)).
2. Edit the readable copies.
3. Run `bash tools/hash-mods.sh HASHTAB readable`.

### Adding a software version

1. Build the new lookup table on the updated tablet and copy it, and `/usr/bin/xochitl`, to your computer.
2. Run `bash tools/check-compat.sh xochitl VERSION HASHTAB` (needs Python 3.14 or later).
3. Fix what fails. Test every mod and the screen copy on a tablet.
4. Only then add the number to `versions.txt`, run `tools/hash-mods.sh` and make a release.

The `check/` folder this creates contains reMarkable's code. Never share it.

## How it was made

The code was written with the help of an AI coding assistant and tried on one reMarkable 2. Review it before you rely on it.

## Licence and credits

[GPL-3.0](LICENSE). See [CREDITS.md](CREDITS.md).

Weather data by [Open-Meteo.com](https://open-meteo.com/), licensed [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Its free service is for [non-commercial use](https://open-meteo.com/en/terms).
