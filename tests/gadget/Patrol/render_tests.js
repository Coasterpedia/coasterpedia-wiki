/*
 * Renders every Patrol component to HTML in node, in the states that matter.
 *
 * templates.js only asks whether a template compiles. This asks whether it
 * RUNS: every expression, computed property and method a state reaches is
 * evaluated, with real Vue, the real core logic and a stubbed network. A typo'd
 * method name or a computed that throws on real-shaped data fails here instead
 * of on the wiki.
 *
 * Server rendering never runs mounted(), so each state is set up through data
 * directly; the network calls those hooks make are covered by the api stub.
 *
 * Run:  node Gadgets/Patrol-harness/render_tests.js
 * Needs Gadgets/ImageWizard-harness/node_modules (npm install there once).
 */
'use strict';
const fs = require( 'fs' );
const path = require( 'path' );
const assert = require( 'assert' );

const NM = path.join( __dirname, '..', 'ImageWizard-harness', 'node_modules' );
const vue = require( path.join( NM, 'vue' ) );
const { compile } = require( path.join( NM, '@vue/compiler-dom' ) );
const { parse } = require( path.join( NM, '@vue/compiler-sfc' ) );
const { renderToString } = require( path.join( NM, '@vue/server-renderer' ) );

const DIR = path.join( __dirname, '..', 'Patrol' );
const NOW = Date.now();
const iso = ( daysAgo ) => new Date( NOW - daysAgo * 86400000 ).toISOString();

global.window = global;
global.mw = {
	config: { get: ( k ) => ( { wgUserName: 'ExampleAdmin' } )[ k ] },
	util: { getUrl: ( t ) => '/wiki/' + String( t ).replace( / /g, '_' ) },
	notify: () => {},
	Title: { newFromText: ( t ) => ( { getTalkPage: () => ( { getPrefixedText: () => 'Talk:' + t } ) } ) }
};

const core = require( path.join( DIR, 'patrol-core.js' ) );

// The api module's surface, every call answered locally.
const api = {
	me: () => 'ExampleAdmin',
	rights: () => Promise.resolve( [ 'patrol' ] ),
	talkTitle: ( t ) => 'Talk:' + t,
	linkTarget: ( v ) => ( /\[\[([^\]|#]+)/.exec( v || '' ) || [ null, v || '' ] )[ 1 ],
	joinsEarlier: () => null,
	isThanked: ( id ) => id === 999,
	followUp: () => '',
	draftMessage: () => Promise.resolve( 'Hi there' )
};
[ 'fetchEdits', 'fetchUploads', 'editorInfo', 'talkInfo', 'diffHtml', 'pageText', 'revisionText', 'duplicates',
	'rideDates', 'patrolRevs', 'patrolRcid', 'addNote', 'markDone', 'sendMessage', 'undoRun', 'deletePage',
	'proposeDeletion', 'redirectPage', 'moveToDraft', 'copyField', 'fileDetails', 'userFiles', 'searchPages', 'saveFields', 'fixChecks',
	'batchMoves', 'batchState', 'moveBack', 'categoryMembers', 'refresh', 'thank', 'postWelcome', 'fetchWork', 'workChange', 'replyNote', 'notYet', 'updateNote', 'previewHtml', 'fetchNominations', 'dependents', 'createdBy', 'redirectTarget', 'redirectNominated', 'deleteNominated', 'keepNominated', 'discussNomination' ].forEach( ( k ) => {
	api[ k ] = () => new Promise( () => {} );
} );

// Codex, as components that render their slots and nothing else.
function stub( name ) {
	return vue.defineComponent( {
		name: name,
		inheritAttrs: false,
		props: [ 'modelValue', 'open', 'title', 'primaryAction', 'defaultAction', 'disabled', 'action', 'weight', 'type', 'inputValue', 'menuItems' ],
		render() {
			const s = this.$slots;
			const kids = [];
			[ 'label', 'description', 'default', 'help-text' ].forEach( ( k ) => { if ( s[ k ] ) { kids.push( ...s[ k ]() ); } } );
			if ( name === 'CdxDialog' ) {
				if ( !this.open ) { return null; }
				kids.unshift( vue.h( 'h2', this.title ) );
				if ( this.primaryAction ) { kids.push( vue.h( 'button', this.primaryAction.label ) ); }
			}
			// A text input's value, where the assertions can see it.
			const attrs = { 'data-cdx': name };
			if ( typeof this.modelValue === 'string' ) {
				attrs[ 'data-value' ] = this.modelValue;
			}
			if ( typeof this.inputValue === 'string' ) {
				attrs[ 'data-value' ] = this.inputValue;
			}
			if ( this.disabled ) {
				attrs[ 'data-disabled' ] = 'true';
			}
			// A lookup's menu, open.
			( this.menuItems || [] ).forEach( ( m ) => { kids.push( vue.h( 'span', { 'data-menu-item': m.value }, m.label ) ); } );
			return vue.h( 'div', attrs, kids );
		}
	} );
}
const codex = {};
[ 'CdxButton', 'CdxMessage', 'CdxField', 'CdxTextArea', 'CdxTextInput', 'CdxCheckbox', 'CdxDialog', 'CdxRadio', 'CdxLookup' ].forEach( ( n ) => { codex[ n ] = stub( n ); } );

const cache = {};
function load( file ) {
	if ( cache[ file ] ) {
		return cache[ file ];
	}
	const src = fs.readFileSync( path.join( DIR, file ), 'utf8' );
	const sfc = parse( src, { filename: file } ).descriptor;
	const m = { exports: {} };
	const req = ( id ) => {
		if ( id === 'vue' ) { return vue; }
		if ( id === '@wikimedia/codex' ) { return codex; }
		if ( id === './patrol-api.js' ) { return api; }
		if ( id === './patrol-core.js' ) { return core; }
		if ( id === './patrol-checks.js' ) { return require( path.join( DIR, 'patrol-checks.js' ) ); }
		// Leaflet is the browser's; server rendering never mounts the map.
		if ( id === './coord-picker-map.js' ) { return { ensureLeaflet: () => new Promise( () => {} ), PickerMap: function () {} }; }
		if ( /\.vue$/.test( id ) ) { return load( id.replace( './', '' ) ); }
		throw new Error( 'unexpected require ' + id );
	};
	new Function( 'require', 'module', 'exports', sfc.script.content )( req, m, m.exports );
	const code = compile( sfc.template.content, { mode: 'function', hoistStatic: false } ).code;
	m.exports.render = new Function( 'Vue', code )( vue );
	// Mark it runtime-compiled, as the browser build does, so the with() scope
	// resolves globals like `undefined` instead of warning.
	m.exports.render._rc = true;
	cache[ file ] = m.exports;
	return m.exports;
}

// A component with some of its data replaced, and optional computed overrides.
function withData( file, over, computed ) {
	const base = load( file );
	return vue.defineComponent( {
		extends: base,
		data() {
			return Object.assign( base.data ? base.data.call( this ) : {}, over );
		},
		computed: computed || {}
	} );
}

// Server rendering resolves with() globals through the non-runtime proxy, so
// every `undefined` in a template warns. That one is noise; any other warning
// is printed, since it usually means a real missing property.
const warnings = [];
async function html( comp, props ) {
	const app = vue.createSSRApp( comp, props || {} );
	app.config.warnHandler = ( msg ) => {
		if ( !/Property undefined was accessed/.test( msg ) ) {
			warnings.push( msg );
		}
	};
	return renderToString( app );
}

let pass = 0, fail = 0;
async function t( name, fn ) {
	try {
		await fn(); pass++;
	} catch ( e ) {
		fail++; console.log( 'FAIL ' + name + '\n  ' + ( e.stack || e ).toString().split( '\n' ).slice( 0, 4 ).join( '\n  ' ) );
	}
}
const has = ( s, needle ) => assert.ok( s.indexOf( needle ) !== -1, 'missing: ' + needle + '\n' + s.slice( 0, 600 ) );

// ── fixtures ────────────────────────────────────────────────────────────────
const rc = [
	{ type: 'edit', pageid: 1, ns: 0, title: 'Kettingmolen', user: 'ExampleBirch', revid: 12, old_revid: 11, timestamp: iso( 2 ), oldlen: 100, newlen: 239 },
	{ type: 'edit', pageid: 1, ns: 0, title: 'Kettingmolen', user: 'ExampleBirch', revid: 11, old_revid: 10, timestamp: iso( 2 ), oldlen: 100, newlen: 100 },
	{ type: 'edit', pageid: 3, ns: 0, title: 'Underlandet', user: 'Liseberg_fan', revid: 5, old_revid: 4, timestamp: iso( 86 ), oldlen: 10, newlen: 422 },
	{ type: 'new', pageid: 2, ns: 0, title: 'Luge Métabief', user: 'ExampleYew', revid: 15, old_revid: 0, timestamp: iso( 22 ), oldlen: 0, newlen: 2310 }
];
const runs = core.groupRuns( rc );
const ketting = runs.filter( ( r ) => r.title === 'Kettingmolen' )[ 0 ];
const luge = runs.filter( ( r ) => r.isNew )[ 0 ];
const editor = {
	user: 'ExampleBirch', editcount: 1293, registration: '2026-06-11T00:00:00Z',
	history: core.messageHistory( [ { user: 'ExampleAdmin', timestamp: iso( 9 ), comment: 'Patrol message: Citation formatting (Flying Orca)' } ], 'ExampleBirch' )
};
const talk = { title: 'Talk:Kettingmolen', exists: true, threads: 1, touched: iso( 40 ), notes: [], open: [
	{ index: 0, reasons: [ 'source' ], note: 'x', open: true }
] };
const uploads = [
	{ key: 'rc1', rcid: 1, title: 'File:Orion (Kings Island) 2026 01.jpg', user: 'ExampleJuniper', timestamp: iso( 1 ), tags: [ 'imagewizard', 'imagewizard-url', 'imagewizard-flickr' ], lane: 'fetched', source: 'Flickr' },
	{ key: 'rc2', rcid: 2, title: 'File:Lightning Rod (Dollywood) 2026 03.jpg', user: 'ExampleJuniper', timestamp: iso( 1 ), tags: [ 'imagewizard', 'imagewizard-own' ], lane: 'own', source: 'Own work' },
	{ key: 'rc3', rcid: 3, title: 'File:Lightning Rod (Dollywood) 2026 01.jpg', user: 'ExampleJuniper', timestamp: iso( 1 ), tags: [ 'imagewizard', 'imagewizard-own' ], lane: 'own', source: 'Own work' }
];
const details = {
	'File:Orion (Kings Island) 2026 01.jpg': { title: 'File:Orion (Kings Island) 2026 01.jpg', thumb: '/t.jpg', url: '/f.jpg', width: 640, height: 480, attraction: 'Orion', park: '[[Kings Island]]', camera: '' }
};
const files = [ 1, 2, 3, 4 ].map( ( i ) => ( { title: 'File:Lightning Rod (Dollywood) 2026 0' + i + '.jpg', thumb: '/t' + i, width: 6000, height: 4000, timestamp: iso( 1 ), camera: 'Canon EOS 250D' } ) );
files[ 2 ] = { title: 'File:Lightning Rod (Dollywood) 2026 03.jpg', thumb: '/t3', width: 1080, height: 720, timestamp: iso( 1 ), camera: '' };

// A Rename batch: the manufacturer, a product, and a ride relabelled later.
const renameRc = [
	{ type: 'edit', pageid: 40, ns: 0, title: 'Heinz Fähtz', user: 'ExampleJuniper', revid: 41, old_revid: 40, timestamp: iso( 1 ), oldlen: 1779, newlen: 1781,
		comment: 'Corrected the name from Heinz Fahtz to Heinz Fähtz, with Rename', tags: [ 'rename' ] },
	{ type: 'edit', pageid: 50, ns: 0, title: 'Twister (Heinz Fähtz product)', user: 'ExampleJuniper', revid: 42, old_revid: 39, timestamp: iso( 1 ), oldlen: 643, newlen: 645,
		comment: 'Corrected the manufacturer’s name to Heinz Fähtz, with Rename', tags: [ 'rename' ] },
	{ type: 'edit', pageid: 60, ns: 0, title: 'Blue Hawaii', user: 'ExampleJuniper', revid: 43, old_revid: 38, timestamp: iso( 1 ), oldlen: 1197, newlen: 1201,
		comment: 'Links and categories use the corrected names, with Rename', tags: [ 'rename' ] }
];
const renameBatch = core.groupBatches( core.groupRuns( renameRc ) ).batches[ 0 ];
const renameMoves = [
	{ from: 'Heinz Fahtz', to: 'Heinz Fähtz', timestamp: iso( 1 ), comment: '' },
	{ from: 'Twister (Heinz Fahtz product)', to: 'Twister (Heinz Fähtz product)', timestamp: iso( 1 ), comment: '' }
];

( async function () {
	await t( 'app: a Rename batch is one row in the queue, and opens the batch view', async () => {
		const items = runs.concat( [ renameBatch ] );
		const s = await html( withData( 'patrol-app.vue', { runs: items, uploads: uploads, order: 'newest', selectedKey: renameBatch.key } ) );
		has( s, 'Edits 4' );
		has( s, 'Heinz Fahtz → Heinz Fähtz' );
		has( s, 'ExampleJuniper · Rename · 3 pages' );
		has( s, 'made with Rename' );
		has( s, 'Mark all 3 patrolled' );
	} );
	await t( 'batch: the moves, each page with its summary, and the actions', async () => {
		const s = await html( withData( 'patrol-batch.vue', { moves: renameMoves, shown: { [ renameBatch.runs[ 0 ].key ]: true },
			diffs: { [ renameBatch.runs[ 0 ].key ]: '<tr><td>diff</td></tr>' } } ), { batch: renameBatch } );
		has( s, '2 moves' );
		has( s, 'Heinz Fahtz → <a' );
		has( s, '3 pages edited' );
		has( s, 'Corrected the manufacturer’s name to Heinz Fähtz' );
		assert.ok( s.indexOf( 'with Rename</span>' ) === -1, 'the gadget’s signature is dropped from each line' );
		has( s, '<tbody><tr><td>diff</td></tr></tbody>' );
		has( s, 'Revert all…' );
		has( s, 'Message ExampleJuniper ↗' );
	} );
	await t( 'batch: the revert panel says what it does, and waits for the move log', async () => {
		const s = await html( withData( 'patrol-batch.vue', { moves: null, mode: 'revert' } ), { batch: renameBatch } );
		has( s, 'Reading the move log…' );
		has( s, 'Waiting for the move log' );
		has( s, 'Revert it all' );
		const s2 = await html( withData( 'patrol-batch.vue', { moves: renameMoves, mode: 'revert' } ), { batch: renameBatch } );
		has( s2, 'moves 2 pages and categories back to their old titles' );
		has( s2, 'Reverted the rename by ExampleJuniper' );
	} );
	await t( 'batch: a failed step is marked on its row, and the batch stays to be patrolled', async () => {
		const k = renameBatch.runs[ 2 ].key;
		const s = await html( withData( 'patrol-batch.vue', { moves: renameMoves, failed: 1, reverted: true,
			states: { [ k ]: { kind: 'failed', words: 'The page has been edited since' }, m0: { kind: 'done', words: 'Moved back' } } } ), { batch: renameBatch } );
		has( s, 'pt-batch__state--failed' );
		has( s, 'The page has been edited since' );
		has( s, 'Moved back' );
		has( s, 'One step didn’t work' );
		has( s, 'Mark all 3 patrolled' );
	} );
	await t( 'batch: someone else patrolled it meanwhile', async () => {
		const seen = Object.assign( {}, renameBatch, { seen: { kind: 'handled', count: 3, user: 'ExampleAdmin', timestamp: iso( 0 ), mine: false } } );
		const s = await html( withData( 'patrol-batch.vue', { moves: renameMoves, pending: { start: () => {}, words: '' } } ), { batch: seen } );
		has( s, 'ExampleAdmin patrolled these 3 edits' );
		has( s, 'Next in the queue' );
		has( s, 'Carry on anyway' );
		const aged = Object.assign( {}, renameBatch, { seen: { kind: 'expired', count: 3, user: '', timestamp: '', mine: false } } );
		const s2 = await html( withData( 'patrol-batch.vue', { moves: renameMoves, pending: { start: () => {}, words: '' } } ), { batch: aged } );
		assert.ok( s2.indexOf( 'Carry on anyway' ) === -1, 'aged out: nothing to act on' );
	} );
	await t( 'app: edits queue, oldest first, with the expiry chip', async () => {
		const s = await html( withData( 'patrol-app.vue', { runs: runs, uploads: uploads, order: 'oldest', selectedKey: 'none' } ) );
		has( s, 'Edits 3' );
		has( s, 'Uploads 3' );
		has( s, 'Oldest first' );
		assert.ok( /Expires in [34] days/.test( s ), 'expiry chip' );
		assert.ok( s.indexOf( 'Underlandet' ) < s.indexOf( 'Kettingmolen' ), 'oldest first' );
		has( s, '1 expire within a week' );
	} );
	await t( 'app: a run someone else patrolled stays in place, marked; new edits wait behind Show', async () => {
		const marked = runs.map( ( r ) => Object.assign( {}, r, r.title === 'Kettingmolen' ? { seen: { kind: 'handled', count: 2, user: 'ExampleAdmin', timestamp: iso( 0 ) } } : {} ) );
		const s = await html( withData( 'patrol-app.vue', { runs: marked, uploads: uploads, order: 'oldest', selectedKey: 'none', newEdits: 3 } ) );
		has( s, '3 new edits since the queue loaded' );
		has( s, 'pt-queue__row--settled' );
		has( s, '<span class="t-chip">Patrolled by ExampleAdmin</span>' );
		has( s, 'Kettingmolen' );
	} );
	await t( 'app: uploads tab renders the lanes and says what it hid', async () => {
		const s = await html( withData( 'patrol-app.vue', { runs: [], uploads: uploads, tab: 'uploads', deletedUploads: Array.from( { length: 143 }, ( _, i ) => i ) } ) );
		has( s, 'Fetched 1' );
		has( s, 'Uploaded 2' );
		has( s, '143 deleted files hidden' );
		has( s, 'Mark them patrolled' );
	} );
	await t( 'run: the change, the editor and open notes', async () => {
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '<tr><td>x</td></tr>' }, loading: false } ), { run: ketting } );
		has( s, 'Patrol 2 edits' );
		has( s, '1,293 edits since June 2026 · 1 earlier message' );
		has( s, '1 open note, below' );
		has( s, 'No source or poor-quality source' );
		has( s, 'Revert…' );
		has( s, 'Quick fix…' );
		has( s, '+139 bytes' );
	} );
	await t( 'run: open notes can be marked done, sent back or edited from here', async () => {
		const reviewing = { title: 'Talk:Kettingmolen', exists: true, threads: 0, touched: iso( 0 ), notes: [], open: [
			{ index: 0, reasons: [ 'source' ], note: 'Needs a source for [[Gosetto|the maker]]', by: 'ExampleAdmin', date: '2026-09-23', open: true, reviewing: true, fixedby: 'ExampleMaple' }
		] };
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: reviewing, diff: { kind: 'diff', html: '' } } ), { run: ketting } );
		has( s, '1 open note, below' );
		has( s, 'Talk</a>: last changed' );
		assert.ok( s.indexOf( '0 threads' ) === -1, 'no "0 threads"' );
		has( s, 'Being reviewed' );
		has( s, 'Needs a source for the maker' );
		has( s, 'fixed by ExampleMaple, waiting for review' );
		has( s, 'Mark done' );
		has( s, 'Not yet' );
		has( s, 'Edit note' );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: reviewing, diff: { kind: 'diff', html: '' }, noteOpen: 0, noteKind: 'edit', noteReasons: [ 'source' ] } ), { run: ketting } );
		has( s, 'Save note' );
		core.VOCAB.reasons.forEach( ( r ) => has( s, r.label ) );
	} );
	await t( 'run: links the change added, and a Changes / Page switch', async () => {
		const added = require( path.join( DIR, 'patrol-checks.js' ) ).addedLinks( '', 'x<ref>{{Cite web |url=https://gosetto.com/other-products/party-dance/ |archive-url=https://web.archive.org/web/1/x}}</ref>' );
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '' }, added: added } ), { run: ketting } );
		has( s, 'Links added' );
		has( s, 'href="https://gosetto.com/other-products/party-dance/"' );
		has( s, '<strong>gosetto.com</strong>/other-products/party-dance/' );
		has( s, 'archived copy' );
		has( s, '>Changes</button>' );
		has( s, '>Page</button>' );
		has( s, 'Edit ↗' );
		has( s, 'Revert and edit ↗' );
	} );
	await t( 'run: a new page switches between the page and its wikitext', async () => {
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, text: '{{Infobox ride}}\nPoppis', diff: { kind: 'preview', html: '<p>Body</p>' }, view: 'source' } ), { run: luge } );
		has( s, '>Wikitext</button>' );
		has( s, '<pre class="pt-source">{{Infobox ride}}' );
		assert.ok( s.indexOf( 'Revert and edit' ) === -1, 'nothing to undo on a new page' );
	} );
	await t( 'run: a settled run blocks its actions until the reader moves on or carries on', async () => {
		const seen = Object.assign( {}, ketting, { seen: { kind: 'handled', count: 2, user: 'ExampleAdmin', timestamp: new Date( NOW - 120000 ).toISOString() } } );
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '' } } ), { run: seen } );
		has( s, 'ExampleAdmin patrolled these 2 edits 2 minutes ago.' );
		has( s, 'Next in the queue' );
		has( s, 'Stay on this one' );
		assert.ok( /data-disabled="true">\s*Patrol 2 edits/.test( s ), 'patrol disabled' );
		// Edited since: said, but a plain patrol stays open.
		const edited = Object.assign( {}, ketting, { seen: { kind: 'edited', count: 0, user: 'ExampleAdmin', timestamp: new Date( NOW - 60000 ).toISOString() } } );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '' } } ), { run: edited } );
		has( s, 'ExampleAdmin edited the page 1 minute ago, after this change.' );
		assert.ok( s.indexOf( 'Next in the queue' ) === -1, 'informational only' );
		assert.ok( !/data-disabled="true">\s*Patrol 2 edits/.test( s ), 'patrol open' );
		// Stopped mid-action by it: now it asks.
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert', pending: { words: 'x' } } ), { run: edited } );
		has( s, 'Carry on anyway' );
	} );
	await t( 'run: revert with a Needs work note, and a revert done in the editor', async () => {
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert', revertNote: true, reasons: [ 'source' ] } ), { run: ketting } );
		has( s, 'Also leave a Needs work note on the article' );
		has( s, 'What the article still needs' );
		has( s, 'Leaves the note on Talk:Kettingmolen.' );
		has( s, 'Revert in the editor instead ↗' );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert', revertInEditor: true } ), { run: ketting } );
		has( s, 'Reverted in the editor' );
		has( s, 'Patrol and send' );
		has( s, 'Patrols the edits you undid in the editor.' );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, editorOpened: 'undo', diff: { kind: 'diff', html: '' } } ), { run: ketting } );
		has( s, 'The undo is open in the editor.' );
		has( s, 'Patrol and tell ExampleBirch…' );
	} );
	await t( 'run: needs work panel lists every reason and the composer', async () => {
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '' }, mode: 'needs-work', reasons: [ 'citation' ] } ), { run: ketting } );
		core.VOCAB.reasons.forEach( ( r ) => has( s, r.label ) );
		has( s, 'Patrol and add note' );
		has( s, 'Goes on Talk:Kettingmolen' );
		has( s, 'Same reason' );
	} );
	await t( 'run: revert panel, and vandalism sends nothing', async () => {
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert' } ), { run: ketting } );
		has( s, 'Why revert?' );
		has( s, 'Revert and send' );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert', revertReason: 'vandalism' } ), { run: ketting } );
		has( s, 'No message is sent for this reason.' );
		assert.ok( s.indexOf( 'Revert and send' ) === -1 );
	} );
	await t( 'run: revert for another reason asks for it in words', async () => {
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert' } ), { run: ketting } );
		assert.ok( s.indexOf( 'value="other"' ) > s.indexOf( 'value="vandalism"' ), 'Other is listed last' );
		assert.ok( s.indexOf( 'I&#39;ve undone your edit to Kettingmolen:' ) === -1 );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert', revertReason: 'other' } ), { run: ketting } );
		has( s, 'Goes in the edit summary and the message' );
		assert.ok( /data-disabled="true"[^>]*>Revert and send/.test( s ), 'no submit without a reason' );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'revert', revertReason: 'other', revertWhy: 'it repeats the History section' } ), { run: ketting } );
		assert.ok( !/data-disabled="true"[^>]*>Revert and send/.test( s ), 'a reason enables it' );
	} );
	await t( 'run: a coordinate change is listed above the map', async () => {
		const coords = core.coordChanges(
			'{{Infobox ride\n|coord_lat=52.4389\n|coord_long=5.7660\n}}{{Infobox past\n|park=[[Dreamland]]\n|coord_lat=51.38\n|coord_long=1.38\n}}',
			'{{Infobox ride\n|coord_lat=52.4392\n|coord_long=5.7660\n}}{{Infobox past\n|park=[[Dreamland]]\n|coord_lat=51.38\n|coord_long=x\n}}' );
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '' }, coords: coords } ), { run: ketting } );
		has( s, 'Coordinates' );
		has( s, 'Current location' );
		has( s, 'Moved 33 m, from 52.4389, 5.7660 to 52.4392, 5.7660.' );
		has( s, 'Past location at Dreamland' );
		has( s, 'which isn&#39;t a coordinate the map can read' );
		has( s, 'pt-coords__map' );
		has( s, 'Satellite' );
		assert.strictEqual( s.split( 'Show on map' ).length - 1, 1, 'only the row not on the map offers it' );
		// One change to the article's own location needs no label.
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '' }, coords: coords.slice( 0, 1 ) } ), { run: ketting } );
		assert.ok( s.indexOf( 'Current location' ) === -1 );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, diff: { kind: 'diff', html: '' } } ), { run: ketting } );
		assert.ok( s.indexOf( 'pt-coords' ) === -1, 'nothing when no coordinate changed' );
	} );
	await t( 'run: a new page offers draft or delete, with the duplicate compare', async () => {
		const text = '{{Infobox roller coaster\n|name = Luge Métabief\n|park = [[Station de Métabief]]\n|opened = 14 July 2022\n}}<ref>x</ref>';
		const s = await html( withData( 'patrol-run.vue', {
			editor: editor, talk: talk, text: text, mode: 'fate', fate: 'duplicate', target: 'Luge des Cimes (Métabief)',
			compared: 'Luge des Cimes (Métabief)',
			dupes: [ { page: 'Luge des Cimes (Métabief)', score: 0.5 } ],
			compareRows: [ { key: 'opened', value: '14 July 2022', existing: '', status: 'only' } ]
		} ), { run: luge, rights: [ 'patrol', 'delete' ] } );
		has( s, 'What happens to it?' );
		has( s, 'Duplicate of an existing article' );
		has( s, 'opening date' );
		has( s, 'Copy across' );
		has( s, 'Redirect “Luge Métabief” there instead of deleting it' );
		has( s, 'Redirect and send' );
		has( s, 'What was written stays in its history.' );
		assert.ok( !/data-disabled="true"[^>]*>Redirect and send/.test( s ), 'submit enabled once compared' );
	} );
	await t( 'run: a duplicate without the redirect is deleted', async () => {
		const s = await html( withData( 'patrol-run.vue', {
			editor: editor, talk: talk, text: '', mode: 'fate', fate: 'duplicate', redirect: false,
			target: 'Luge des Cimes (Métabief)', compared: 'Luge des Cimes (Métabief)'
		} ), { run: luge, rights: [ 'patrol', 'delete' ] } );
		has( s, 'Delete and send' );
	} );
	await t( 'run: a patroller can redirect a duplicate without proposing deletion', async () => {
		const s = await html( withData( 'patrol-run.vue', {
			editor: editor, talk: talk, text: '', mode: 'fate', fate: 'duplicate',
			target: 'Luge des Cimes (Métabief)', compared: 'Luge des Cimes (Métabief)'
		} ), { run: luge, rights: [ 'patrol' ] } );
		has( s, 'Redirect and send' );
		assert.ok( s.indexOf( 'Tags the page with {{Delete}}' ) === -1, 'no {{Delete}} hint' );
	} );
	await t( 'run: the duplicate box suggests articles, and waits for one that exists', async () => {
		const s = await html( withData( 'patrol-run.vue', {
			editor: editor, talk: talk, text: '', mode: 'fate', fate: 'duplicate', target: 'Luge des',
			targetItems: [ { value: 'Luge des Cimes (Métabief)', label: 'Luge des Cimes (Métabief)' }, { value: 'Luge des Neiges', label: 'Luge des Neiges' } ]
		} ), { run: luge, rights: [ 'patrol', 'delete' ] } );
		has( s, 'data-cdx="CdxLookup" data-value="Luge des"' );
		has( s, 'data-menu-item="Luge des Neiges"' );
		assert.ok( /data-disabled="true"[^>]*>Redirect and send/.test( s ), 'submit waits for a real article' );
	} );
	await t( 'run: without the delete right it proposes deletion', async () => {
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, mode: 'fate', fate: 'little' } ), { run: luge, rights: [ 'patrol' ] } );
		has( s, 'Propose deletion and send' );
		has( s, 'Tags the page with {{Delete}} for an admin.' );
	} );
	await t( 'run: new page preview shows sources and the duplicate warning', async () => {
		const s = await html( withData( 'patrol-run.vue', {
			editor: editor, talk: talk, text: '{{Infobox ride\n|name = A\n|park = \n}}<ref>a</ref><ref name="b">b</ref>',
			diff: { kind: 'preview', html: '<p>Body</p>' }, dupes: [ { page: 'Luge des Cimes (Métabief)', score: 0.5 } ]
		} ), { run: luge } );
		has( s, '2 references' );
		has( s, '1 of 2 fields filled' );
		has( s, 'Possibly a duplicate of' );
		has( s, 'Draft or delete…' );
	} );
	await t( 'run: the checks list dates and a missing References section, with one fix', async () => {
		const checks = require( path.join( DIR, 'patrol-checks.js' ) );
		const before = '{{Infobox ride\n|country = France\n}}\nIt opened on 2nd June 1999.';
		const after = before + ' It closed on the 21st of September 2024.<ref>a</ref>';
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: checks.check( before, after ) } ), { run: runs[ 0 ] } );
		has( s, 'Worth fixing' );
		has( s, '“the 21st of September 2024” should be “21 September 2024”' );
		has( s, '“2nd June 1999” should be “2 June 1999”' );
		has( s, 'Already on the page' );
		has( s, '1 citation, but no References heading or &lt;references /&gt; tag' );
		has( s, 'Fix all 3' );
	} );
	await t( 'run: an opening date in the wrong field, fixable or only flagged', async () => {
		const checks = require( path.join( DIR, 'patrol-checks.js' ) );
		const box = '{{Infobox roller coaster\n|status = under construction\n|opened = 2027\n}}';
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: checks.check( '', box, 2026 ) } ), { run: runs[ 0 ] } );
		has( s, 'Status is under construction, but the date is in “opened”. Move 2027 to “opening”.' );
		has( s, 'Fix it' );
		const old = box.replace( '2027', '2019' );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: checks.check( old, old, 2026 ) } ), { run: runs[ 0 ] } );
		has( s, 'but “opened” says 2019. One of the two is wrong' );
		assert.ok( s.indexOf( 'Fix it' ) === -1 );
	} );
	await t( 'run: a bare length, and one in the other system', async () => {
		const checks = require( path.join( DIR, 'patrol-checks.js' ) );
		const box = '{{Infobox roller coaster\n|units = metric\n|country = Denmark\n}}\n';
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: checks.check( box, box + 'It is 2 meters longer and 50 feet tall.', 2026 ) } ), { run: runs[ 0 ] } );
		has( s, '“2 meters” should be “{{metres|2}}”' );
		has( s, '“50 feet” should be “{{feet|50}}”. This article uses metric units' );
		has( s, 'Fix all 2' );
	} );
	await t( 'run: bold after the lead is one row', async () => {
		const checks = require( path.join( DIR, 'patrol-checks.js' ) );
		const lead = '{{Infobox roller coaster\n|country = Denmark\n}}\n\'\'\'Kamelen\'\'\' is a coaster.\n\n==Layout==\n';
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: checks.check( lead, lead + 'But \'\'\'Kamelen\'\'\' is \'\'\'longer\'\'\'. Again \'\'\'Kamelen\'\'\'.', 2026 ) } ), { run: runs[ 0 ] } );
		has( s, 'Only the subject in the first sentence is bold. Unbold “Kamelen” (2 times), “longer”.' );
		has( s, 'Added in this edit' );
		has( s, 'Fix it' );
	} );
	await t( 'run: other rows, and what Fix all leaves', async () => {
		const checks = require( path.join( DIR, 'patrol-checks.js' ) );
		const old = 'x.\n\n==External Links==\ny';
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: checks.check( old, old + '\n==Trivia==\n* z', 2026 ) } ), { run: runs[ 0 ] } );
		has( s, '“External Links” should be “External links”.' );
		has( s, '“Trivia”: work these into the rest of the article.' );
		has( s, 'Fix it' );
		has( s, 'One needs a person, so it leaves that alone.' );
		const d = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: { count: 3 }, checksDone: [ 'date format', 'heading names', 'bold' ] } ), { run: runs[ 0 ] } );
		has( d, 'Fixed the date format, heading names and bold.' );
	} );
	await t( 'run: a moved page shows its title now, and where it was', async () => {
		const moved = Object.assign( {}, luge, { title: 'Luge (Métabief)', movedFrom: 'Luge （Métabief）' } );
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, moved: { user: 'ExampleAdmin', timestamp: iso( 10 ) } } ), { run: moved } );
		has( s, '>Luge (Métabief)</a>' );
		has( s, 'Moved here from “Luge （Métabief）” since it was created, by ExampleAdmin 10 days ago.' );
	} );
	await t( 'run: after the fix, a line says what changed', async () => {
		const s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, checks: { count: 2 }, checksDone: [ 'date format', 'references section' ] } ), { run: runs[ 0 ] } );
		has( s, 'Fixed the date format and references section.' );
		assert.ok( s.indexOf( 'Worth fixing' ) === -1 );
	} );
	await t( 'quick fix: the Grand Huit product, marked and summarised', async () => {
		const text = '{{Infobox roller coaster\n|name         = Grand Huit\n|country      = France\n|product      = \n|history      = one\ntwo\n}}';
		const box = core.readInfobox( text );
		const values = {};
		box.order.forEach( ( k ) => { values[ k ] = box.params[ k ]; } );
		values.product = '[[Galaxi (product)|Galaxi]]';
		const s = await html( withData( 'patrol-quickfix.vue', {
			page: { title: 'Grand Huit (Mirapolis)', text: text, timestamp: 'x' }, box: box, values: values, summary: 'Add product'
		} ), { run: luge } );
		has( s, 'Find a field' );
		has( s, 'Changed' );
		has( s, 'What changes' );
		has( s, '[[Galaxi (product)|Galaxi]]' );
		has( s, 'Add product' );
		has( s, 'Save and patrol' );
		has( s, 'Spans several lines' );
		has( s, 'Tell ExampleYew what changed' );
	} );
	await t( 'quick fix: telling is the message, so no second checkbox', async () => {
		const text = '{{Infobox roller coaster\n|name = A\n|product = \n}}';
		const box = core.readInfobox( text );
		const s = await html( withData( 'patrol-quickfix.vue', { page: { text: text }, box: box, values: { name: 'A', product: '' }, tell: true, msgText: 'Hi there' } ), { run: luge } );
		has( s, 'Parameter issue' );
		has( s, 'Earlier messages to ExampleYew' );
		assert.ok( s.indexOf( 'Leave ExampleYew a message' ) === -1, 'no opt-out inside an opt-in' );
	} );
	await t( 'quick fix: the filter narrows the fields', async () => {
		const text = '{{Infobox roller coaster\n|name = A\n|product = \n|product_variant = \n|opened = \n}}';
		const box = core.readInfobox( text );
		const values = {};
		box.order.forEach( ( k ) => { values[ k ] = box.params[ k ]; } );
		const s = await html( withData( 'patrol-quickfix.vue', { page: { text: text }, box: box, values: values, filter: 'prod' } ), { run: luge } );
		has( s, 'pt-fix-product_variant' );
		assert.ok( s.indexOf( 'pt-fix-opened' ) === -1, 'opened filtered out' );
		assert.ok( s.indexOf( 'What changes' ) === -1, 'nothing changed yet' );
	} );
	await t( 'composer: no history says so', async () => {
		const s = await html( load( 'patrol-composer.vue' ), { user: 'X', page: 'P', reasons: [ 'citation' ], history: [], text: 'Hello' } );
		has( s, 'Earlier messages to X: none in the last 12 months.' );
		has( s, 'Leave X a message' );
	} );
	await t( 'uploads: fetched grid flags low resolution and holds', async () => {
		const s = await html( withData( 'patrol-uploads.vue', { details: details, held: { rc1: true } } ), { uploads: uploads } );
		has( s, 'Orion' );
		has( s, 'Low resolution' );
		has( s, 'Held' );
		has( s, 'Patrol the 0 not held' );
	} );
	await t( 'file: odd one out against the uploader\'s usual camera', async () => {
		const d = { title: uploads[ 1 ].title, thumb: '/x', url: 'https://coasterpedia.net/f.jpg', width: 1080, height: 720, size: 212000, camera: '', taken: '', attraction: 'Lightning Rod', park: '[[Dollywood]]' };
		const s = await html( withData( 'patrol-file.vue', { own: d, files: files, editor: { editcount: 360, registration: iso( 800 ), history: [] }, dates: { opened: '2016-06-01', closed: '' } } ),
			{ item: uploads[ 1 ], queue: uploads, rights: [ 'patrol' ] } );
		has( s, 'No camera data at all' );
		has( s, 'Doesn&#39;t match their other photos (Canon EOS 250D, 6000 × 4000)' );
		has( s, 'Unknown (the ride opened in 2016)' );
		has( s, 'Canon EOS 250D on 3' );
		has( s, 'tineye.com/search?url=https%3A%2F%2Fcoasterpedia.net%2Ff.jpg' );
		has( s, 'Different' );
		has( s, 'Propose deletion…' );
	} );
	await t( 'file: a found photo shows its source, and no camera flags', async () => {
		const item = { key: 'rc9', rcid: 9, title: 'File:Lasten Autorata (Linnanmäki) 01.jpg', user: 'ExampleRowan', timestamp: iso( 1 ), tags: [ 'imagewizard', 'imagewizard-file' ], lane: 'own', source: 'Other source' };
		const doc = core.fileDoc( '{{Image documentation\n|attraction=Lasten Autorata\n|park=Linnanmäki\n|source=Other / not listed\n' +
			'|url=https://www.finna.fi/Record/hkm.1F55\n|license=custom\n}}\n{{Cc-by-4.0}}' );
		const d = { title: item.title, thumb: '/x', url: 'https://coasterpedia.net/f.jpg', width: 2400, height: 1600, size: 900000, camera: '', taken: '', attraction: 'Lasten Autorata', park: 'Linnanmäki', doc: doc };
		const s = await html( withData( 'patrol-file.vue', { own: d, files: files, editor: { editcount: 360, registration: iso( 800 ), history: [] } } ),
			{ item: item, queue: [ item ], rights: [ 'patrol' ] } );
		has( s, 'Where it&#39;s from' );
		has( s, 'Found elsewhere' );
		has( s, 'href="https://www.finna.fi/Record/hkm.1F55"' );
		has( s, 'finna.fi ↗' );
		has( s, 'Cc-by-4.0' );
		has( s, 'No author credited' );
		has( s, 'Uploaded from their device, not fetched' );
		has( s, '>Linnanmäki</a>' );
		assert.ok( s.indexOf( 'No camera data at all' ) === -1, 'camera data is not evidence for a found photo' );
		assert.ok( s.indexOf( 'match their other photos' ) === -1, 'nor is the uploader\'s usual camera' );
	} );
	await t( 'file: delete panel lists the file reasons', async () => {
		const s = await html( withData( 'patrol-file.vue', { own: null, files: files, editor: { history: [] }, deleting: true, reason: 'watermark' } ),
			{ item: uploads[ 1 ], queue: uploads, rights: [ 'delete' ] } );
		core.VOCAB.deleteFile.forEach( ( r ) => has( s, r.label ) );
		has( s, 'Why delete it?' );
	} );
	await t( 'file: Other asks for the reason in words before it deletes', async () => {
		const props = { item: uploads[ 1 ], queue: uploads, rights: [ 'delete' ] };
		let s = await html( withData( 'patrol-file.vue', { own: null, files: files, editor: { history: [] }, deleting: true, reason: 'other' } ), props );
		assert.ok( s.indexOf( '>Other<' ) > s.indexOf( 'Heavily edited' ), 'Other is listed last' );
		has( s, 'Goes in the deletion log and the message' );
		assert.ok( /data-disabled="true"[^>]*>Delete</.test( s ), 'no delete without a reason' );
		s = await html( withData( 'patrol-file.vue', { own: null, files: files, editor: { history: [] }, deleting: true, reason: 'other', why: 'it shows the queue' } ), props );
		assert.ok( !/data-disabled="true"[^>]*>Delete</.test( s ), 'a reason enables it' );
	} );
	await t( 'run: a new page can be deleted for another reason, in words', async () => {
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, text: '', mode: 'fate', fate: 'other' } ), { run: luge, rights: [ 'delete' ] } );
		assert.ok( s.indexOf( 'value="other"' ) > s.indexOf( 'value="vandalism"' ), 'Other is listed last' );
		has( s, 'Goes in the deletion log and the message, after “I&#39;ve removed Luge Métabief:”' );
		assert.ok( /data-disabled="true"[^>]*>Delete and send/.test( s ), 'no delete without a reason' );
		s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk, text: '', mode: 'fate', fate: 'other', fateWhy: 'it copies the press release' } ), { run: luge } );
		has( s, 'Propose deletion and send' );
		assert.ok( !/data-disabled="true"[^>]*>Propose deletion and send/.test( s ), 'a reason enables it' );
	} );
	await t( 'quick fix: Other alone asks what was corrected', async () => {
		const text = '{{Infobox roller coaster\n|name = A\n|product = \n}}';
		const box = core.readInfobox( text );
		let s = await html( withData( 'patrol-quickfix.vue', { page: { text: text }, box: box, values: { name: 'A', product: '' }, tell: true, reasons: [ 'other' ] } ), { run: luge } );
		has( s, 'What you corrected' );
		s = await html( withData( 'patrol-quickfix.vue', { page: { text: text }, box: box, values: { name: 'A', product: '' }, tell: true, reasons: [ 'other', 'parameter' ] } ), { run: luge } );
		assert.ok( s.indexOf( 'What you corrected' ) === -1, 'a named reason does the wording' );
	} );
	await t( 'fix dialog: open with reasons and composer', async () => {
		const s = await html( withData( 'patrol-fix-dialog.vue', {
			isOpen: true, info: { user: 'ExampleAlder', page: 'Meteor Speedway', oldid: 1, newid: 2 }, editor: { history: [] }, reasons: [ 'parameter' ]
		} ) );
		has( s, 'Tell ExampleAlder what changed' );
		has( s, 'Parameter issue' );
		has( s, 'Send' );
		has( s, 'Earlier messages to ExampleAlder' );
		assert.ok( s.indexOf( 'Leave ExampleAlder a message' ) === -1, 'the dialog is the message' );
	} );

	await t( 'greet: thank on every item, the welcome only where it is needed', async () => {
		const fresh = Object.assign( {}, editor, { needsWelcome: true } );
		let s = await html( withData( 'patrol-run.vue', { editor: editor, talk: talk } ), { run: ketting } );
		has( s, '>Thank<' );
		assert.ok( s.indexOf( 'Post welcome message' ) === -1, 'not offered to someone already welcomed' );
		s = await html( withData( 'patrol-run.vue', { editor: fresh, talk: talk } ), { run: luge } );
		has( s, 'Post welcome message' );
		s = await html( withData( 'patrol-file.vue', { own: null, files: files, editor: fresh } ), { item: Object.assign( { revid: 7 }, uploads[ 1 ] ), queue: uploads } );
		has( s, '>Thank<' );
		has( s, 'Post welcome message' );
		s = await html( withData( 'patrol-batch.vue', { moves: renameMoves } ), { batch: renameBatch } );
		has( s, '>Thank<' );
	} );
	await t( 'greet: sent, failed, and never for yourself or a logged-out editor', async () => {
		const p = { user: 'New', revid: 5, editor: { needsWelcome: true } };
		let s = await html( withData( 'patrol-greet.vue', { thanks: 'done', welcome: 'done' } ), p );
		has( s, 'Thanked' );
		has( s, 'Welcomed on <a href="/wiki/User_talk:New"' );
		s = await html( withData( 'patrol-greet.vue', { welcome: 'done', already: true } ), p );
		has( s, 'Already welcomed' );
		s = await html( withData( 'patrol-greet.vue', { error: 'Couldn\'t thank New: no' } ), p );
		has( s, 'role="alert"' );
		s = await html( load( 'patrol-greet.vue' ), Object.assign( {}, p, { revid: 999 } ) );
		has( s, 'Thanked' );
		s = await html( load( 'patrol-greet.vue' ), Object.assign( {}, p, { user: 'ExampleAdmin' } ) );
		assert.ok( s.indexOf( 'Thank' ) === -1 && s.indexOf( 'welcome' ) === -1, 'nothing for yourself' );
		s = await html( load( 'patrol-greet.vue' ), { user: '1.2.3.4', revid: 5, editor: { anon: true, needsWelcome: false } } );
		assert.ok( s.indexOf( 'Thank' ) === -1, 'logged-out editors can\'t be thanked' );
	} );

	// ── Needs work ──────────────────────────────────────────────────────────
	const noteOf = ( o ) => Object.assign( { index: 0, reasons: [ 'source' ], note: '', user: 'ExampleIvy', revs: '403597-543037', by: 'ExampleAdmin', date: '2026-11-11', fixed: '', fixedby: '', open: true, reviewing: false }, o );
	const workItem = ( title, o, note ) => Object.assign( { key: 'Talk:' + title + ':0', talk: 'Talk:' + title, title: title, note: noteOf( note ), noted: '2026-11-11T18:40:00.000Z', base: '2026-11-11T18:40:00.000Z',
		thread: [], elsewhere: [], reply: null, edit: null, gone: false, redirect: false }, o );
	const asked = { user: 'ExampleIvy', time: '2026-11-13T02:45:00.000Z', text: 'Is [[Pretparken]] better?\nhttps://pretparken.be/x' };
	const work = [
		workItem( 'Mustekala', { thread: [ { user: 'ExampleAsh', time: '2026-11-09T11:38:00.000Z', text: 'Fixed, ready for review.' } ] }, { reviewing: true, fixed: '2026-11-09', fixedby: 'ExampleAsh' } ),
		workItem( 'Africa Cruise', { thread: [ asked ], reply: asked } ),
		workItem( 'Fun Ship', {}, { user: 'ExamplePear', revs: '0-466668' } )
	];
	const change = { from: 543037, to: 562209, diff: '<tr><td>new</td></tr>', added: [ { url: 'https://pretparken.be/x', host: 'pretparken.be', archive: false } ] };

	await t( 'app: the Needs work tab counts what is waiting for a patroller, and sorts the notes', async () => {
		const s = await html( withData( 'patrol-app.vue', { runs: [], uploads: [], tab: 'work', work: work, workKey: work[ 1 ].key } ) );
		has( s, 'Needs work 2</button>' );
		has( s, 'Ready to check · 1' );
		has( s, 'ExampleAsh says it&#39;s fixed' );
		has( s, 'Reply or edit since · 1' );
		has( s, 'Waiting for an editor · 1' );
		has( s, 'Show it' );
		assert.ok( s.indexOf( 'Fun Ship' ) === -1, 'the waiting list starts closed' );
	} );
	await t( 'app: Needs work loads on its own, and says so when it fails', async () => {
		let s = await html( withData( 'patrol-app.vue', { tab: 'work' } ) );
		has( s, 'Loading the notes…' );
		assert.ok( s.indexOf( 'Loading the queue' ) === -1 );
		s = await html( withData( 'patrol-app.vue', { tab: 'work', workError: 'Couldn\'t load the notes: x' } ) );
		has( s, 'load the notes: x' );
		s = await html( withData( 'patrol-app.vue', { tab: 'work', work: [] } ) );
		has( s, 'No open notes.' );
	} );
	await t( 'work: the waiting list opens, and its rows say whose edits they are', async () => {
		const s = await html( withData( 'patrol-work.vue', { showWaiting: true } ), { items: work, selectedKey: work[ 2 ].key, now: NOW } );
		has( s, 'Hide them' );
		has( s, 'From ExamplePear&#39;s page' );
	} );
	await t( 'work item: the note, the conversation, the links added and the change', async () => {
		const s = await html( withData( 'patrol-work-item.vue', { change: change, loading: false } ), { item: work[ 1 ] } );
		has( s, 'ExampleIvy replied on 13 November 2026.' );
		has( s, '<a href="/wiki/Pretparken"' );
		has( s, 'href="https://pretparken.be/x"' );
		has( s, 'Special:Diff/403597/543037' );
		has( s, 'Changes since the note on 11 November 2026' );
		has( s, '<tbody><tr><td>new</td></tr></tbody>' );
		has( s, 'Mark done…' );
		has( s, 'Reply…' );
	} );
	await t( 'work item: a claimed fix is marked done with a reply, or sent back', async () => {
		let s = await html( withData( 'patrol-work-item.vue', { change: change, loading: false, mode: 'done', words: 'Done, thanks.' } ), { item: work[ 0 ] } );
		has( s, 'Being reviewed' );
		has( s, 'ExampleAsh said this was fixed on 9 November 2026.' );
		has( s, 'Reply to ExampleAsh' );
		has( s, 'and it notifies ExampleAsh' );
		has( s, 'Mark done and reply' );
		has( s, 'Show the change' );
		s = await html( withData( 'patrol-work-item.vue', { change: change, loading: false, mode: 'reply' } ), { item: work[ 0 ] } );
		has( s, 'What&#39;s still needed?' );
		has( s, 'Send back' );
		assert.ok( s.indexOf( 'data-disabled' ) === -1, 'words are optional when sending back' );
	} );
	await t( 'work item: an empty reply can\'t be sent, and an edit keeps the reasons', async () => {
		let s = await html( withData( 'patrol-work-item.vue', { change: change, loading: false, mode: 'reply', words: ' ' } ), { item: work[ 1 ] } );
		has( s, 'data-disabled="true"' );
		has( s, 'The note stays open' );
		s = await html( withData( 'patrol-work-item.vue', { change: change, loading: false, mode: 'edit', reasons: [ 'type' ], noteText: 'n' } ), { item: work[ 1 ] } );
		has( s, 'Type or product mismatch' );
		has( s, 'Save note' );
	} );
	await t( 'work item: someone not in the note\'s thread is mentioned, so the reply reaches them', async () => {
		const over = { change: change, loading: false, mode: 'reply', words: 'Hi' };
		let s = await html( withData( 'patrol-work-item.vue', over ), { item: work[ 1 ] } );
		has( s, 'and it notifies ExampleIvy.' );
		const aside = Object.assign( {}, work[ 1 ], { thread: [], elsewhere: [ Object.assign( { heading: 'Rainbow Rocks' }, asked ) ] } );
		s = await html( withData( 'patrol-work-item.vue', over ), { item: aside } );
		has( s, 'It starts with a mention of ExampleIvy, which notifies them.' );
		has( s, 'under “Rainbow Rocks” on the talk page' );
		const edited = Object.assign( {}, work[ 1 ], { thread: [], reply: null, edit: { user: 'ExampleCedar', timestamp: iso( 3 ), revid: 9 } } );
		s = await html( withData( 'patrol-work-item.vue', over ), { item: edited } );
		has( s, 'Reply to ExampleCedar' );
		s = await html( withData( 'patrol-work-item.vue', { change: change, loading: false } ), { item: edited } );
		has( s, 'Mark done <kbd>D</kbd>' );
	} );
	await t( 'work item: nothing changed shows the page; a deleted article says so', async () => {
		let s = await html( withData( 'patrol-work-item.vue', { change: { from: 1, to: 1, diff: null, added: [] }, loading: false, view: 'page', pageHtml: '<p>the page</p>' } ), { item: work[ 2 ] } );
		has( s, 'The article hasn&#39;t changed since the note on 11 November 2026' );
		has( s, '<p>the page</p>' );
		has( s, 'Mark done <kbd>D</kbd>' );
		s = await html( withData( 'patrol-work-item.vue', { loading: false } ), { item: Object.assign( {}, work[ 2 ], { gone: true } ) } );
		has( s, 'This article has been deleted' );
		assert.ok( s.indexOf( 'Edit article' ) === -1 );
	} );

	// ── Deletion ────────────────────────────────────────────────────────────
	const nom = ( o ) => Object.assign( { key: 'del' + o.title, title: 'Tongue', ns: 0, revid: 5, text: '', reason: 'Worth merging with [[cutback]]?', afd: '', fromAfd: false, redirectTo: '',
		talk: 'Talk:' + o.title, nominator: 'ExampleElm', nominated: iso( 24 ), discussion: null }, o );
	const noms = [ nom( { title: 'Tongue', text: '{{Infobox ride\n|opened = 1954\n|park = [[Kennywood]]\n}}' } ), nom( { title: 'Safari', nominated: iso( 300 ), reason: 'is the same ride as [[Le Cachot]]', fromAfd: true } ),
		nom( { title: 'Wheel', discussion: { comments: [ { user: 'ExampleAdmin', time: iso( 2 ), text: 'Keep it?' } ], last: { user: 'ExampleAdmin', time: iso( 2 ), text: 'Keep it?' }, replied: false } } ) ];
	const deps = { links: 90, more: false, redirects: [ 'Dog tongue' ], members: 0, used: 0 };
	const other = { title: 'Cutback', text: '{{Infobox ride\n|opened = \n|park = [[Kennywood]]\n}}', html: '<p>c</p>', lead: 'A cutback is an inversion', deps: { links: 118, more: false, redirects: [] } };
	const admin = { item: noms[ 0 ], rights: [ 'patrol', 'delete' ] };
	const base = { loading: false, html: '<p>t</p>', lead: 'The tongue is', deps: deps, other: other, target: 'Cutback', creator: 'ExampleWillow' };
	await t( 'app: the Deletion tab counts what there is to decide, longest-waiting first', async () => {
		let s = await html( withData( 'patrol-app.vue', { runs: [], uploads: [], tab: 'deletion', noms: noms, nomKey: noms[ 0 ].key, rights: [ 'delete' ] } ) );
		has( s, 'Deletion 2</button>' );
		has( s, 'To decide · 2' );
		has( s, 'Being discussed · 1' );
		has( s, 'ExampleElm · is the same ride as Le Cachot' );
		assert.ok( s.indexOf( 'Safari' ) < s.indexOf( 'Tongue' ), 'oldest first' );
		s = await html( withData( 'patrol-app.vue', { tab: 'deletion', noms: [] } ) );
		has( s, 'No pages are nominated for deletion.' );
	} );
	await t( 'deletion: why, both pages side by side, and nothing chosen to begin with', async () => {
		const s = await html( withData( 'patrol-deletion-item.vue', base ), admin );
		has( s, 'Nominated by ExampleElm on ' );
		has( s, '<a href="/wiki/cutback"' );
		has( s, 'Would stay: <a href="/wiki/Cutback"' );
		has( s, 'A cutback is an inversion' );
		has( s, '>118</a>' );
		has( s, 'Redirect it to Cutback' );
		has( s, 'Delete it' );
		has( s, 'data-disabled="true">Choose what should happen' );
	} );
	await t( 'deletion: a patroller who isn\'t an admin isn\'t offered Delete', async () => {
		const s = await html( withData( 'patrol-deletion-item.vue', base ), { item: noms[ 0 ], rights: [ 'patrol' ] } );
		assert.ok( s.indexOf( 'Delete it' ) === -1 );
		has( s, 'Only an admin can delete a page.' );
	} );
	await t( 'deletion: redirecting offers what only the nominated page has, and the message', async () => {
		const s = await html( withData( 'patrol-deletion-item.vue', Object.assign( { pick: 'redirect' }, base ) ), admin );
		has( s, 'Only on the nominated page' );
		has( s, '<span>1954</span>' );
		has( s, 'The redirect to this page will go to the new one too: Dog tongue.' );
		has( s, 'Thanks for nominating [[Tongue]]. I&#39;ve redirected it to [[Cutback]]' );
		has( s, 'Redirect the page' );
		assert.ok( s.indexOf( 'data-disabled' ) === -1 );
	} );
	await t( 'deletion: a target that isn\'t settled blocks the redirect', async () => {
		const s = await html( withData( 'patrol-deletion-item.vue', Object.assign( { pick: 'redirect' }, base, { target: 'Cutb' } ) ), admin );
		has( s, 'data-disabled="true">Redirect the page' );
	} );
	await t( 'deletion: deleting says what breaks, and offers the redirects', async () => {
		const s = await html( withData( 'patrol-deletion-item.vue', Object.assign( { pick: 'remove' }, base ) ), admin );
		has( s, '90 articles link here. Redirecting the page would keep those links working.' );
		has( s, 'Delete the redirect to it as well: Dog tongue' );
		has( s, 'data-value="Worth merging with cutback?"' );
	} );
	await t( 'deletion: keeping needs a reason', async () => {
		let s = await html( withData( 'patrol-deletion-item.vue', Object.assign( { pick: 'keep' }, base ) ), admin );
		has( s, 'data-disabled="true">Keep the page' );
		s = await html( withData( 'patrol-deletion-item.vue', Object.assign( { pick: 'keep', keepWhy: 'RCDB lists it' }, base ) ), admin );
		has( s, 'I&#39;ve kept it: RCDB lists it' );
	} );
	await t( 'deletion: asking mentions whoever nominated and made the page; carrying on doesn\'t', async () => {
		let s = await html( withData( 'patrol-deletion-item.vue', Object.assign( { pick: 'ask', ask: 'x' }, base ) ), admin );
		has( s, 'a mention of ExampleElm and ExampleWillow, which notifies them' );
		has( s, 'Start the discussion' );
		s = await html( withData( 'patrol-deletion-item.vue', Object.assign( { pick: 'ask', ask: 'x' }, base ) ), { item: noms[ 2 ], rights: [] } );
		has( s, 'Carry on the discussion' );
		has( s, 'Keep it?' );
		assert.ok( s.indexOf( 'a mention of' ) === -1 );
	} );
	await t( 'deletion: files, categories and redirects lose the choices that make no sense', async () => {
		let s = await html( withData( 'patrol-deletion-item.vue', { loading: false, deps: Object.assign( {}, deps, { members: 4 } ), pick: 'remove' } ), { item: nom( { title: 'Category:X', ns: 14 } ), rights: [ 'delete' ] } );
		assert.ok( s.indexOf( 'Redirect it' ) === -1 );
		has( s, '4 pages are still in this category.' );
		s = await html( withData( 'patrol-deletion-item.vue', { loading: false } ), { item: nom( { title: 'Schöne', redirectTo: 'Schoene' } ), rights: [] } );
		has( s, 'It&#39;s already a redirect to Schoene.' );
		has( s, 'Keep the redirect' );
		assert.ok( s.indexOf( 'Redirect it' ) === -1 );
	} );

	if ( warnings.length ) {
		fail++;
		console.log( 'FAIL Vue warnings:\n  ' + Array.from( new Set( warnings ) ).join( '\n  ' ) );
	}
	console.log( `\n${ pass } passed, ${ fail } failed` );
	process.exit( fail ? 1 : 0 );
}() );
