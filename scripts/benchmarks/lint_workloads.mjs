const series = (n, render, separator = '\n') => Array.from({ length: n }, (_, i) => render(i)).join(separator);
const single = (name, size, text, args = []) => ({ name, size, files: [text + '\n'], args });
const enable = id => ['--enable-rule', id];
const disable = id => ['--disable-rule', id];
const react = id => ['--jsx-runtime', 'react-dom', ...enable(id)];
const duplicate = 'no-duplicate-condition';

function controlFlow(allOff) {
  const positive = single('duplicate-positive', 2, 'let f = x => if x == 1 {0} else if x == 1 {1} else {2}');
  return [
    { ...positive, expected: [duplicate] },
    { ...positive, name: 'duplicate-override', config: {
      overrides: [{ paths: ['src/Example0.res'], rules: { [duplicate]: false } }],
    } },
    { ...single('guard-positive', 2, 'let f = v => switch v { | Some(x) if x == 1 => 0 | Some(x) if x == 1 => 1 | _ => 2 }'),
      expected: [duplicate] },
    ...[16, 64, 120].flatMap(n => {
      const chain = test => `let f = x => ${series(n, i => `if ${test(i + 1000)} {${i}}`, ' else ')} else {${n}}`;
      const stable = chain(i => `x == ${i}`);
      const calls = chain(i => `eqx(${i})`);
      const guards = series(n, i => `| Some(x) if x == ${i + 1000} => ${i}`, ' ');
      return [
        single('chain', n, stable), single('calls', n, calls),
        single('chain-disabled', n, stable, disable(duplicate)),
        single('calls-disabled', n, calls, disable(duplicate)),
        single('chain-unrelated', n, stable, [...allOff, ...enable('no-console')]),
        single('guards', n, `let f = v => switch v { ${guards} | _ => ${n} }`),
      ];
    }),
  ];
}

function recursion() {
  // Bound repeated paths on the unoptimized implementation.
  return [8, 15, 18].flatMap(n => [false, true].map(repeated => {
    const functions = series(n, i => {
      const next = i + 1;
      const body = next === n ? 'x' : `f${next}(x) + ${repeated ? 'f' : 'g'}${next}(x)`;
      return `${i ? 'and' : 'let rec'} f${i} = x => ${body}`;
    });
    return single(repeated ? 'repeated-edge' : 'single-edge', n, functions, enable('no-self-compare'));
  }));
}

function scopes(allOff) {
  return [160, 800, 1600].flatMap(n => [false, true].flatMap(wide => {
    const modules = series(16, i => {
      const count = wide ? (i === 0 ? n : 0) : n / 16;
      const types = series(count, j => `  type t${i * count + j} = int`);
      return `module M${i} = {\n${types}\n}`;
    }, '\n\n');
    const name = wide ? 'wide' : 'distributed';
    return [single(name, n, modules), single(`${name}-off`, n, modules, allOff)];
  }));
}

function elements(sizes, tags, rule) {
  return sizes.flatMap(n => tags.map(tag =>
    single(tag, n, `let view = <>\n${`  <${tag} />\n`.repeat(n)}</>`, react(rule))));
}

function projects(allOff) {
  return [4, 8, 16].flatMap(size => {
    const files = Array.from({ length: size }, (_, i) => series(4, j => `let x${j} = ${i + j}`) + '\n');
    const project = ['--project', '.'];
    return [
      { name: 'explicit', size, files },
      { name: 'project', size, files, args: project },
      { name: 'project-off', size, files, args: [...project, ...allOff] },
    ];
  });
}

export const workloadGroups = {
  'control-flow': controlFlow,
  recursion,
  scopes,
  accessibility: () => elements([200, 800, 1600], ['aside', 'input'], 'jsx-a11y/alt-text'),
  dom: () => elements([300, 1500, 3000], ['footer', 'button'], 'react/no-children-prop'),
  events: () => [200, 1000, 2000].flatMap(n => ['Widget', 'Vitest'].map(name =>
    single(name, n, series(n, i => `${name}.test("case${i}", () => ())`),
      ['--test-framework', 'rescript-vitest-3', ...enable('test/no-focused-tests')]))),
  react: () => [400, 2200, 4400].flatMap(n => {
    const values = `let values = () => [${series(n, i => i, ', ')}]`;
    return [single('constants', n, values), single('nested-components', n, values, react('react/no-unstable-nested-components'))];
  }),
  comments: () => [400, 1200, 2400].flatMap(n => [false, true].map(comment =>
    single(comment ? 'comments' : 'whitespace', n,
      series(n, i => `let f${i} = () => {\n  ${i}\n}\n${comment ? '// note' : '       '}`), disable('blank-lines')))),
  projects,
};
