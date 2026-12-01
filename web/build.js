import { build } from 'esbuild';
import { compileTemplate } from 'vue/compiler-sfc';
import { readFile, copyFile } from 'node:fs/promises';

await build({
  entryPoints: { preview: 'src/main.js', live: 'src/live.js' }, bundle: true, outdir: 'build',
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
await copyFile('index.html', 'build/index.html');
await copyFile('live.html', 'build/live.html');
await copyFile('src/navigation.js', 'build/navigation.js');
await copyFile('node_modules/@lucide/vue/LICENSE', 'build/LUCIDE-LICENSE.txt');
await copyFile('node_modules/vue/LICENSE', 'build/VUE-LICENSE.txt');
