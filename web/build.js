import { build } from 'esbuild';
import { compileTemplate } from 'vue/compiler-sfc';
import { readFile, copyFile, mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

const androidOutput = process.env.ITEMSYNC_ANDROID_WEB_ASSETS;
const outdir = androidOutput || 'build';

const bundled = await build({
  entryPoints: androidOutput ? { live: 'src/live.js' } : { preview: 'src/main.js', live: 'src/live.js' }, bundle: true, outdir,
  write: !androidOutput,
  format: 'iife', minify: true, target: 'es2020', legalComments: 'linked',
  define: { __VUE_OPTIONS_API__: 'false', __VUE_PROD_DEVTOOLS__: 'false',
    __VUE_PROD_HYDRATION_MISMATCH_DETAILS__: 'false', 'process.env.NODE_ENV': '"production"' },
  plugins: [{ name: 'vue-page', setup(builder) {
    builder.onLoad({ filter: /\.html$/ }, async ({ path }) => {
      const { code, errors } = compileTemplate({ source: await readFile(path, 'utf8'), filename: path, id: 'device-page' });
      if (errors.length) throw new Error(errors.join('\n'));
      return { contents: code, loader: 'js' };
    });
  } }]
});
if (androidOutput) {
  await mkdir(outdir, { recursive: true });
  await Promise.all(bundled.outputFiles.map(file => writeFile(file.path, file.contents)));
  await copyFile('android.html', join(outdir, 'android.html'));
}
else {
  await copyFile('index.html', join(outdir, 'index.html'));
  await copyFile('live.html', join(outdir, 'live.html'));
  await copyFile('android.html', join(outdir, 'android.html'));
  await copyFile('src/navigation.js', join(outdir, 'navigation.js'));
}
await copyFile('node_modules/@lucide/vue/LICENSE', join(outdir, 'LUCIDE-LICENSE.txt'));
await copyFile('node_modules/vue/LICENSE', join(outdir, 'VUE-LICENSE.txt'));
