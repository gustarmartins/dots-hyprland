#!/usr/bin/env python3
"""Exercise the shipped Gemini strategy under isolated Qt and its HTTP transport offline."""
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import MagicMock, patch

ROOT = Path(__file__).resolve().parents[1] / 'dots/.config/quickshell/ii'
spec = importlib.util.spec_from_file_location('transport', ROOT / 'scripts/ai/gemini_chat.py')
transport = importlib.util.module_from_spec(spec)
spec.loader.exec_module(transport)


class Transport(unittest.TestCase):
    def setUp(self):
        self.http = MagicMock()
        self.job = dict(key='test-key', model='gemini-4-neon', body={'contents': [{'parts': [{'text': 'hi'}]}]})
        self.events = []
        self.response = self.http.post.return_value.__enter__.return_value
        self.response.status_code = 200

    def test_unfinished_stream(self):
        self.response.iter_lines.return_value = [b'data: {"candidates":[]}', b'']
        with self.assertRaisesRegex(ValueError, 'before a finish'):
            transport.run(self.job, self.http, self.events.append)

    def test_http_error(self):
        self.response.status_code = 429
        self.response.json.return_value = {'error': {'message': 'Quota exceeded'}}
        with self.assertRaisesRegex(ValueError, '429: Quota exceeded'):
            transport.run(self.job, self.http, self.events.append)

    def test_attachment_and_stream(self):
        with patch.object(transport, 'upload', return_value={'uri': 'test-uri', 'mimeType': 'video/mp4'}):
            self.job['file'] = 'test.mp4'
            self.response.iter_lines.return_value = [b': keepalive', b'data: {"candidates":',
                b'data: [{"finishReason":"STOP"}]}', b'']
            transport.run(self.job, self.http, self.events.append)
        self.assertEqual(self.events[0]['uploadedFile']['uri'], 'test-uri')
        self.assertEqual(self.job['body']['contents'][-1]['parts'][0]['fileData']['mimeType'], 'video/mp4')
        self.assertNotIn('test-key', self.http.post.call_args.args[0])
        self.assertFalse(self.http.post.call_args.kwargs['allow_redirects'])

    def test_upload_processing(self):
        with tempfile.NamedTemporaryFile(suffix='.mp4') as source:
            source.write(b'video'); source.flush()
            start, finalize, ready = (MagicMock(status_code=200) for _ in range(3))
            start.headers = {'X-Goog-Upload-URL': transport.ORIGIN + '/upload/session'}
            finalize.json.return_value = {'file': {'name': 'files/demo', 'state': 'PROCESSING'}}
            ready.json.return_value = {'name': 'files/demo', 'state': 'ACTIVE', 'uri': 'demo-uri'}
            self.http.post.side_effect = [start, finalize]
            self.http.get.return_value = ready
            with patch.object(transport.time, 'sleep'):
                self.assertEqual(transport.upload(self.http, source.name)['uri'], 'demo-uri')
            self.assertEqual(self.http.get.call_args.args[0], transport.ORIGIN + '/v1beta/files/demo')


class Strategy(unittest.TestCase):
    def test_qml(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name in ['Gemini4.js', 'ApiStrategy.qml', 'AiModel.qml', 'AiMessageData.qml', 'GeminiApiStrategy.qml']:
                shutil.copy(ROOT / 'services/ai' / name, root)
            funcs = root / 'imports/qs/modules/common/functions'
            funcs.mkdir(parents=True)
            (funcs / 'qmldir').write_text('module qs.modules.common.functions\nsingleton FileUtils 1.0 FileUtils.qml\n')
            (funcs / 'FileUtils.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {}\n')
            (root / 'tst_strategy.qml').write_text(QML)
            for name in ('home','config','state','data','cache','run'):
                (root / name).mkdir(mode=0o700)
            env = dict(PATH=os.environ['PATH'], HOME=str(root/'home'), QT_QPA_PLATFORM='offscreen',
                       QT_QUICK_BACKEND='software', QML_DISABLE_DISK_CACHE='1')
            for name, folder in [('CONFIG_HOME','config'),('STATE_HOME','state'),('DATA_HOME','data'),
                                 ('CACHE_HOME','cache'),('RUNTIME_DIR','run')]:
                env['XDG_' + name] = str(root/folder)
            proc = subprocess.run(['dbus-run-session','--','/usr/lib/qt6/bin/qmltestrunner','-input',tmp,
                                   '-import',str(root/'imports')], env=env, capture_output=True, text=True, timeout=30)
            self.assertEqual(proc.returncode, 0, proc.stdout + proc.stderr)


QML = r'''import QtQuick
import QtTest
import "Gemini4.js" as G
TestCase {
    name: "GeminiChat"
    GeminiApiStrategy { id: api }
    AiModel { id: model; model: "gemini-4-hydrogen"; omit_temperature: true }
    Component { id: message; AiMessageData { model: "gemini-4-hydrogen"; role: "assistant" } }
    function test_signedHistory() {
        const msg = createTemporaryObject(message, this);
        const signed = [{text:"answer",thoughtSignature:"signed"}, {functionCall:{id:"one",name:"alpha",args:{}}},
                        {functionCall:{id:"two",name:"beta",args:{}}}];
        const data = {candidates:[{content:{parts:signed},finishReason:"STOP"}],
                      usageMetadata:{promptTokenCount:10,candidatesTokenCount:3,thoughtsTokenCount:4,cachedContentTokenCount:2,totalTokenCount:17}};
        const parsed = api.parseResponseLine("data: " + JSON.stringify(data), msg);
        compare(parsed.tokenUsage.total,17);
        compare(parsed.tokenUsage.thoughts,4);
        compare(parsed.tokenUsage.cached,2);
        compare(msg.responseContent,"answer");
        const response = G.responses(signed.slice(1).map(p=>p.functionCall),'[{"ok":1},{"ok":2}]');
        const turns = [{role:"user",content:"hi"},msg,{role:"user",providerParts:response}];
        const body = G.buildBody(api.buildRequestData(model,turns,"test",0.1,[], ""), "xhigh",
                                 G.parseOptions('{"generationConfig":{"responseMimeType":"application/json"}}'));
        compare(body.contents[1].parts,signed);
        compare(body.contents[2].parts[1].functionResponse.id,"two");
        compare(body.generationConfig.thinkingConfig.thinkingLevel,"XHIGH");
        verify(body.generationConfig.temperature === undefined);
        compare(body.generationConfig.responseMimeType,"application/json");
    }
    function test_statusEvents() {
        const msg = createTemporaryObject(message, this);
        compare(api.parseResponseLine('data: {"usageMetadata":{"totalTokenCount":7}}',msg).tokenUsage.total,7);
        verify(api.parseResponseLine('data: {"promptFeedback":{"blockReason":"SAFETY"}}',msg).finished);
        verify(msg.content.includes("SAFETY"));
        const item = api.parseResponseLine('data: {"uploadedFile":{"uri":"file","mimeType":"audio/wav"}}',msg);
        compare(item.uploadedFile.uri,"file");
        compare(msg.fileUri,"");
    }
    function test_invalidOptions() {
        let rejected=0;
        for (const text of ['null','{"generationConfig":{"temperature":1}}','{"generationConfig":{"maxOutputTokens":70000}}']) {
            try { G.parseOptions(text); } catch (_) { rejected++; }
        }
        compare(rejected,3);
    }
}
'''
if __name__ == '__main__':
    unittest.main()
