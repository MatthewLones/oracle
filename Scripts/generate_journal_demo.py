"""Generate clearly fictional, nonpersonal journal audio with exact source cues."""
import json
from pathlib import Path
import subprocess
import wave

root = Path(__file__).resolve().parents[1]
work = root / 'work/journal-demo-build'
destination = root / 'MyApp/Resources/Media/JournalDemo'
work.mkdir(parents=True, exist_ok=True)
destination.mkdir(parents=True, exist_ok=True)
days = [
    [
        ("Today I made some space to slow down. I took a walk without my headphones and felt a lot less scattered afterwards.", "A quiet walk without headphones helped clear a scattered mind."),
        ("I've been thinking about which friendships I actually make time for. I want to reach out to Liam and plan something simple this weekend.", "Wanted to reconnect with Liam and make a simple weekend plan."),
        ("The thing I want to carry into tomorrow is a little more intention. One focused hour on Oracle, then an evening away from my phone.", "Set an intention for focused work on Oracle and an evening away from the phone.")
    ],
    [
        ("I felt good about finishing the small things I kept putting off. Once I got started, they took much less time than I expected.", "Finishing postponed tasks brought a sense of relief."),
        ("A call with my family was the best part of the afternoon. Nothing dramatic happened. It was just nice hearing everyone's voices.", "An ordinary family call became the best part of the afternoon."),
        ("I noticed how often I pick up my phone when I'm tired. Tonight I want to cook something properly and leave it in another room.", "Noticed tiredness leading to more phone use and planned a quieter evening cooking.")
    ],
    [
        ("I spent the morning trying to do too many things at once. The work got easier when I picked one thing and gave it my full attention.", "Focusing on one task made an overwhelming morning feel manageable."),
        ("I had coffee with a friend and we talked about making more things together. I'd like to have people around who are excited to try ideas before they feel ready.", "A coffee conversation sparked interest in making things with friends."),
        ("I'm grateful I got outside today, even for twenty minutes. Tomorrow I want to make time for that before getting pulled into the rest of the day.", "Felt grateful for time outside and wanted to make it a regular part of the day.")
    ]
]
manifest = []
for day, lines in enumerate(days):
    pcm = bytearray()
    cues = []
    for index, (text, summary) in enumerate(lines):
        path = work / f'{day}-{index}.wav'
        subprocess.run(['/usr/bin/say', '-r', '160', '-o', str(path), '--file-format=WAVE', '--data-format=LEI16@24000', text], check=True)
        with wave.open(str(path), 'rb') as audio:
            assert audio.getnchannels() == 1 and audio.getframerate() == 24000
            data = audio.readframes(audio.getnframes())
        cues.append({'text': summary, 'seconds': len(pcm) / 48000})
        pcm.extend(data)
        pcm.extend(bytes(24000))
    filename = f'day-{day}.m4a'
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 's16le', '-ar', '24000', '-ac', '1', '-i', 'pipe:0', '-c:a', 'aac', '-b:a', '64k', str(destination / filename)], input=bytes(pcm), check=True)
    manifest.append({'id': f'journal-demo-{day}', 'offset': -day, 'filename': 'JournalDemo/' + filename, 'duration': len(pcm) / 48000, 'bullets': cues})
(destination / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
print('Generated three fictional journal recordings and their timestamped cues.')
