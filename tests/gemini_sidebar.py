#!/usr/bin/env python3
"""Exercise the real Quickshell singleton and Process transport with a disposable desktop."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

source = Path(__file__).resolve().parents[1] / 'dots/.config/quickshell/ii'
with tempfile.TemporaryDirectory(prefix='qs-gemini-') as tmp:
    root = Path(tmp)
    for name in ('home', 'config', 'cache', 'data', 'state', 'run', 'chats', 'prompts', 'scripts/ai'):
        (root/name).mkdir(mode=0o700, parents=True)
    (root/'services').mkdir()
    shutil.copy(source/'services/Ai.qml', root/'services')
    shutil.copytree(source/'services/ai', root/'services/ai')
    def singleton(path, name, body):
        folder = root/path
        folder.mkdir(parents=True, exist_ok=True)
        (folder/(name+'.qml')).write_text('pragma Singleton\nimport QtQuick\nQtObject {\n' + body + '\n}')
    singleton('services','KeyringStorage','readonly property bool loaded: true\nproperty var keyringData: ({apiKeys:{gemini:"fixture"}})')
    singleton('services','SystemInfo','property string distroName: "test"\nproperty string desktopEnvironment:"test"\nproperty string windowingSystem:"offscreen"')
    singleton('services','Translation','function tr(s) { return s }')
    singleton('services','DateTime','property string time:""\nproperty string collapsedCalendarFormat:""')
    singleton('modules/common','Persistent','property var states: ({ai:{model:"gemini-4-hydrogen",thinkingLevel:"high"}})')
    singleton('modules/common','Config','property bool ready:true\nproperty var options: ({policies:{ai:1},ai:{tool:"search",systemPrompt:"Hello"}})')
    singleton('modules/common','Directories','\n'.join(f'property string {name}: '+json.dumps(str(root/folder)) for name,folder in [
        ('defaultAiPrompts','prompts'),('userAiPrompts','prompts'),('aiChats','chats'),('state','state'),('scriptPath','scripts')]))
    singleton('modules/common/functions','FileUtils','function trimFileProtocol(s) { return String(s).replace("file://","") }')
    (root/'scripts/ai/show-installed-ollama-models.sh').write_text('#!/bin/sh\nexit 0\n')
    (root/'scripts/ai/show-installed-ollama-models.sh').chmod(0o700)
    (root/'scripts/ai/gemini_chat.py').write_text('''import json,sys
j=json.loads(sys.stdin.readline())
assert j['model']=='gemini-4-hydrogen' and j['key']=='fixture'
assert j['body']['contents'][-1]['parts']==[{'text':'ping'}]
assert j['body']['tools']==[{'googleSearch':{}}]
assert j['body']['generationConfig']['thinkingConfig']['thinkingLevel']=='HIGH'
print('data: '+json.dumps({'candidates':[{'content':{'parts':[{'text':'pong','thoughtSignature':'test'}]},'finishReason':'STOP'}],'usageMetadata':{'totalTokenCount':12}}))
''')
    (root/'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.services
ShellRoot {
    Component.onCompleted: Qt.callLater(() => {
        console.log("START_MODEL",Ai.getModel().name);
        Ai.sendUserMessage("ping");
    })
    Connections {
        target: Ai
        function onResponseFinished() {
            const last=Ai.messageByID[Ai.messageIDs[Ai.messageIDs.length-1]];
            if (last.responseContent==="pong" && Ai.tokenCount.total===12 && last.providerParts[0].thoughtSignature==="test") console.log("SIDEBAR_OK");
            else console.log("SIDEBAR_FAILED",last.content);
            Qt.quit();
        }
    }
}
''')
    env=dict(PATH=os.environ['PATH'],HOME=str(root/'home'),QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software',
             XDG_RUNTIME_DIR=str(root/'run'),XDG_CONFIG_HOME=str(root/'config'),XDG_CACHE_HOME=str(root/'cache'),
             XDG_STATE_HOME=str(root/'state'),XDG_DATA_HOME=str(root/'data'),QT_NO_XDG_DESKTOP_PORTAL='1')
    cmd=['dbus-run-session','--','qs','-p',str(root/'shell.qml')]
    try:
        run=subprocess.run(cmd, env=env, text=True, capture_output=True, timeout=10)
    except subprocess.TimeoutExpired as exc:
        raise SystemExit((exc.stdout or b'').decode() + (exc.stderr or b'').decode())
    logs=run.stdout + run.stderr
    if run.returncode or 'SIDEBAR_OK' not in logs: raise SystemExit(logs)
    print('Super+A AI service sent a fixture request, streamed the response, preserved its signature and reported usage.')
