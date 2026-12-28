import { connectionSuite } from '../connection/ConnectionTests';
import { markdownSuite } from '../richtext/MarkdownTests';
import { appSuite } from '../../tests/AppTests';
import { folderBrowserSuite } from './FolderBrowserTests';
import { runSuite, Suite } from './TestKit';

/** Runs the store tests on the device and lists the results. */
@ComponentV2
export struct StoreSpike {
  @Local lines: string[] = [];

  aboutToAppear(): void {
    const suite = new Suite();
    folderBrowserSuite().cases.concat(connectionSuite().cases).concat(markdownSuite().cases)
      .concat(appSuite().cases).forEach((test) => suite.it(test.name, test.body));
    runSuite(suite, (line: string) => {
      this.lines.push(line);
    });
  }

  build() {
    List({ space: 8 }) {
      ForEach(this.lines, (line: string) => {
        ListItem() {
          Text(line)
            .fontSize(13)
            .fontColor(line.startsWith('FAIL') ? $r('sys.color.warning') : $r('sys.color.font_primary'))
            .width('100%')
        }
      }, (line: string) => line)
    }
    .padding(16)
    .width('100%')
    .height('100%')
  }
}
