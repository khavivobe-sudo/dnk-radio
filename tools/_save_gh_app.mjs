// Poll the Railway GitHub App installation page and save the "all repositories"
// choice once GitHub re-enables the Save button.
//
// GitHub's form enables Save only after the radio change has propagated through
// its own React state; clicking immediately after the radio reports
// `disabled: true`. Waiting for the enabled state is the correct fix.
import { connect } from './_cdp.mjs';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const c = await connect('http://127.0.0.1:9222', 'github.com/settings/installations');

for (let attempt = 1; attempt <= 12; attempt++) {
  const probe = JSON.parse(
    await c.evaluate(`(() => {
      const radio = document.getElementById('install_target_all');
      const btns = [...document.querySelectorAll('button')];
      const save = btns.find((b) => ((b.innerText || '') + '').trim() === 'Save');
      return JSON.stringify({
        checked: radio ? radio.checked : null,
        saveFound: Boolean(save),
        saveDisabled: save ? save.disabled : null,
      });
    })()`),
  );

  console.log(`[${attempt}] ${JSON.stringify(probe)}`);

  if (probe.checked && probe.saveFound && probe.saveDisabled === false) {
    await c.evaluate(`(() => {
      const save = [...document.querySelectorAll('button')].find((b) => ((b.innerText || '') + '').trim() === 'Save');
      save.click();
      return true;
    })()`);
    console.log('  clicked Save');
    await sleep(8000);
    const st = await c.state();
    console.log(`  now at: ${st.url}`);
    console.log(`  text: ${st.text.slice(0, 200)}`);
    break;
  }

  await sleep(1500);
}

await c.close();
