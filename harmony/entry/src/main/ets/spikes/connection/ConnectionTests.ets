// Decoding ports of iOS `PairPageLinkTests` and `PairingLinkNameTests`, plus the address rules and
// the event stream's parsing.
import { util } from '@kit.ArkTS';
import { HostPolicy, PairingLink, ServerEvent, SseParser } from 'server';
import { assertEqual, assertFails, Suite } from '../store/TestKit';

function pairPage(json: string, padded: boolean = false): string {
  let payload = new util.Base64Helper().encodeToStringSync(new util.TextEncoder().encodeInto(json))
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  if (!padded) {
    payload = payload.replace(/=+$/, '');
  }
  return `https://opencode.ai/pair#${payload}`;
}

export function connectionSuite(): Suite {
  const suite = new Suite();

  suite.it('decodesThePayloadInTheFragment', async () => {
    const json = '{"code":"Ab3_x-9Q","urls":["https://abc.opentunnel.xyz","http://192.168.1.10:4096"]}';
    const expected = new PairingLink('https://abc.opentunnel.xyz', 'Ab3_x-9Q', ['http://192.168.1.10:4096']);
    assertEqual(PairingLink.decode(pairPage(json)), expected);
    assertEqual(PairingLink.decode(pairPage(json, true)), expected);
    assertEqual(PairingLink.decode('  ' + pairPage(json).replace('/pair#', '/pair/#') + '\n'), expected);
  });

  suite.it('payloadsWithURLSafeCharactersDecode', async () => {
    const json = '{"code":"abc","urls":["https://box.example"],"note":"???>>>"}';
    assertEqual(PairingLink.decode(pairPage(json))?.code, 'abc');
  });

  suite.it('badBase64OrJSONIsRejectedButStillRoutedAsPairing', async () => {
    ['https://opencode.ai/pair', 'https://opencode.ai/pair#', 'https://opencode.ai/pair#not*base64',
      'https://opencode.ai/pair#bm90IGpzb24'].forEach((link) => {
      assertEqual(PairingLink.decode(link), undefined);
      assertEqual(PairingLink.isPairingEndpoint(link), true);
    });
  });

  suite.it('missingOrBadFieldsAreRejected', async () => {
    ['{"urls":["https://box.example"]}', '{"code":"abc"}', '{"code":"abc","urls":[]}',
      '{"code":"","urls":["https://box.example"]}', '{"code":"abc","urls":["ftp://box.example"]}'].forEach((json) => {
      assertEqual(PairingLink.decode(pairPage(json)), undefined);
    });
  });

  suite.it('otherHostsPathsAndQueriesAreNotPairPages', async () => {
    const good = pairPage('{"code":"abc","urls":["https://box.example"]}');
    assertEqual(PairingLink.decode(good.replace('opencode.ai', 'evil.example')), undefined);
    assertEqual(PairingLink.decode(good.replace('https://', 'http://')), undefined);
    assertEqual(PairingLink.decode(good.replace('/pair#', '/pairing#')), undefined);
    assertEqual(PairingLink.decode(good.replace('/pair#', '/pair?x=1#')), undefined);
    assertEqual(PairingLink.isPairPage('https://opencode.ai/download'), false);
  });

  suite.it('todaysCodesStillDecode', async () => {
    assertEqual(PairingLink.decode('{"code":"abc","urls":["https://box.example"]}')?.origin, 'https://box.example');
    assertEqual(PairingLink.decode('https://abc.opentunnel.xyz/auth/connect/code')?.code, 'code');
  });

  suite.it('theQRPayloadAndDeepLinkCarryAName', async () => {
    const qr = PairingLink.decode('{"code":"abc","urls":["https://box.example"],"name":" Anomaly Box "}');
    assertEqual(qr?.name, 'Anomaly Box');
    assertEqual(PairingLink.decode('opencode-ios://pair?code=abc&url=https://box.example&name=Anomaly%20Box'), qr);
  });

  suite.it('withoutANameNothingChanges', async () => {
    ['{"code":"abc","urls":["https://box.example"]}', '{"code":"abc","urls":["https://box.example"],"name":"  "}',
      'opencode-ios://pair?code=abc&url=https://box.example',
      'opencode-ios://pair?code=abc&url=https://box.example&name='].forEach((text) => {
      assertEqual(PairingLink.decode(text), new PairingLink('https://box.example', 'abc'));
    });
  });

  suite.it('otherAndRepeatedParametersAreStillRejected', async () => {
    ['opencode-ios://pair?code=abc&url=https://box.example&name=A&name=B',
      'opencode-ios://pair?code=abc&url=https://box.example&name=A&label=B'].forEach((text) => {
      assertEqual(PairingLink.decode(text), undefined);
    });
  });

  suite.it('plainHTTPIsOnlyForPrivateHosts', async () => {
    ['http://127.0.0.1:4110', 'http://localhost', 'http://192.168.1.62:4111', 'http://10.0.0.4', 'http://172.20.1.1',
      'http://100.64.0.3:4096', 'http://box.local', 'http://box.tail1234.ts.net', 'http://mybox', 'http://[fd00::1]',
      'https://example.com'].forEach((url) => assertEqual(`${url} ${HostPolicy.permits(url)}`, `${url} true`));
    ['http://example.com', 'http://8.8.8.8', 'http://172.32.0.1', 'http://100.128.0.1', 'http://192.168.1.62.evil.com',
      'http://ts.net.evil.com', 'ftp://192.168.1.1', 'http://'].forEach((url) =>
    assertEqual(`${url} ${HostPolicy.permits(url)}`, `${url} false`));
  });

  suite.it('theParserJoinsLinesSplitAnywhere', async () => {
    const parser = new SseParser();
    const first = parser.feed(': heartbeat\n\ndata: {"type":"ser');
    assertEqual(first.lines, 1);
    assertEqual(first.payloads, []);
    const second = parser.feed('ver.connected"}\r\n');
    assertEqual(second.payloads, [' {"type":"server.connected"}']);
    assertEqual(ServerEvent.decode(second.payloads[0])?.type, 'server.connected');
  });

  suite.it('aFailureFrameEndsTheStream', async () => {
    await assertFails(async () => {
      ServerEvent.decode('{"_tag":"Boom"}');
    }, 'server failure');
  });

  return suite;
}
