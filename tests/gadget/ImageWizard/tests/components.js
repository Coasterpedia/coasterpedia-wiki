// Drives the real setup() of the components under test. Each .vue file's
// <script> is compiled as-is with a shimmed require (real Vue, the real api
// module with its network calls stubbed over, stubbed Codex and sibling
// components), so the logic under test is the shipping logic.
const fs = require( 'fs' );
const path = require( 'path' );
const Module = require( 'module' );
const vue = require( 'vue' );
// The real wikitext codec — plain CommonJS, no shims needed. Used to read back
// what the file-page editor wrote, which is the only check that actually proves
// a saved page still parses.
const wtCodec = require( __dirname + '/../../ImageWizard/image-wizard-wikitext.js' );

const DIR = __dirname + '/../../ImageWizard/';

global.window = global;
// Main's unsaved-work guard binds beforeunload from setup(), with a watcher that
// fires immediately. Nothing under test depends on it, so no-ops are enough.
global.addEventListener = () => {};
global.removeEventListener = () => {};
global.mw = {
	Api: function () { return {}; },
	config: { get: () => null },
	util: { getUrl: ( t ) => '/wiki/' + t },
	log: { warn: () => {} },
	msg: () => '',
};

// The REAL api module, loaded the way tests/api.js loads it (mw shim, no
// network), so anything a component takes from it — the duplicate-link check,
// validateUpload, MAX_QUEUE — is the shipping helper and not a transcription.
const realApi = ( function () {
	const full = path.join( DIR, 'image-wizard-api.js' );
	const m = new Module( full, null );
	m.filename = full;
	m.paths = Module._nodeModulePaths( DIR );
	m._compile( fs.readFileSync( full, 'utf8' ), full );
	return m.exports;
}() );

// …with the network/browser-bound calls stubbed over the top. Assignment order
// matters: a stub always wins over the real function of the same name.
const apiStub = Object.assign( {}, realApi, {
	getRidesForPark: () => Promise.resolve( apiStub._roster || [] ),
	searchAttractions: ( q, o ) => { apiStub._lastSearch = { q, o }; return Promise.resolve( apiStub._hits || [] ); },
	getInstallations: ( page ) => {
		apiStub._installCalls = ( apiStub._installCalls || [] ).concat( page );
		if ( apiStub._installFail ) { return Promise.reject( new Error( 'read failed' ) ); }
		return Promise.resolve( ( apiStub._installs || {} )[ page ] || [] );
	},
	pageExists: () => Promise.resolve( false ),
	findDisambiguations: () => Promise.resolve( [] ),
	makeThumbDataUrl: () => Promise.resolve( null ),   // needs createImageBitmap
	fetchRemote: ( url ) => {
		apiStub._fetches.push( url );
		const r = apiStub._remote[ url ];
		return r ? Promise.resolve( r ) : Promise.reject( new Error( 'no stub for ' + url ) );
	},
	_fetches: [],
	_remote: {},
} );

function loadVue( file ) {
	const full = path.join( DIR, file );
	const src = fs.readFileSync( full, 'utf8' ).match( /<script>([\s\S]*)<\/script>/ )[ 1 ];
	const m = new Module( full, null );
	m.filename = full;
	m.paths = Module._nodeModulePaths( DIR );
	const realRequire = m.require.bind( m );
	m.require = ( id ) => {
		if ( id === 'vue' ) { return vue; }
		if ( id === '@wikimedia/codex' ) { return new Proxy( {}, { get: () => ( { name: 'stub' } ) } ); }
		if ( id === './image-wizard-api.js' ) { return apiStub; }
		if ( /\.vue$/.test( id ) ) { return { name: 'stub-' + id }; }
		// icons.json ships as its own gadget page and isn't in the repo; the
		// components only ever pass its values through to a Codex icon prop.
		if ( /icons\.json$/.test( id ) ) { return new Proxy( {}, { get: () => 'icon' } ); }
		return realRequire( id );
	};
	m._compile( `(function(require, module, exports){${ src }\n})(module.require, module, module.exports)`, full );
	return m.exports;
}

// setup() hands back raw refs — templates unwrap them, a direct caller must.
// This proxy does it on read (and on write, so `api.search = 'x'` sets the ref).
function unwrap( setupResult ) {
	return new Proxy( setupResult, {
		get: ( t, k ) => vue.unref( t[ k ] ),
		set: ( t, k, v ) => { if ( vue.isRef( t[ k ] ) ) { t[ k ].value = v; } else { t[ k ] = v; } return true; },
	} );
}

let pass = 0, fail = 0;
function eq( got, want, msg ) {
	if ( JSON.stringify( got ) === JSON.stringify( want ) ) { pass++; return; }
	fail++;
	console.log( `  FAIL: ${ msg }\n    expected: ${ JSON.stringify( want ) }\n    got:      ${ JSON.stringify( got ) }` );
}
function battery( n ) { console.log( '== ' + n ); }
const tick = () => new Promise( ( r ) => setTimeout( r, 0 ) );

/* ======================================================== cascade: onType */
const Cascade = loadVue( 'image-wizard-cascade.vue' );

function mountCascade( draft ) {
	const props = vue.reactive( { draft: Object.assign( { rides: [] }, draft ), gps: null } );
	let last = null;
	const api = unwrap( Cascade.setup( props, { emit: ( _e, payload ) => { last = payload; props.draft = payload; } } ) );
	return { api, props, latest: () => last };
}

battery( 'cascade: the attraction kinds accumulate' );
{
	const c = mountCascade( { types: [ 'coaster' ] } );
	c.api.onType( 'ride' );
	eq( c.latest().types, [ 'coaster', 'ride' ], 'ticking a second kind adds it' );
	eq( c.latest().type, null, 'no single `type` survives a mix — a first-of-list would be a lie' );
	eq( c.api.rideTypes, [ 'coaster', 'ride' ], 'both scope the ride search' );
	eq( c.api.showPark, true, 'the park step still shows' );
}
{
	const c = mountCascade( { types: [ 'coaster', 'ride' ] } );
	c.api.onType( 'coaster' );
	eq( c.latest().types, [ 'ride' ], 'unticking removes just that kind' );
	eq( c.latest().type, 'ride', 'and the single shape comes back when one is left' );
}
{
	const c = mountCascade( { types: [ 'coaster' ] } );
	c.api.onType( 'coaster' );
	eq( c.latest().types, [], 'unticking the last kind is allowed — a mis-tap must be undoable' );
	eq( c.api.showPark, false, 'and the cascade closes back up' );
}

battery( 'cascade: the whole-photo answers stay exclusive' );
{
	const c = mountCascade( { types: [ 'coaster', 'ride' ] } );
	c.api.onType( 'park' );
	eq( c.latest().types, [ 'park' ], '"the park itself" replaces the attraction kinds' );
	c.api.onType( 'coaster' );
	eq( c.latest().types, [ 'coaster' ], 'and an attraction kind clears it back' );
}
{
	const c = mountCascade( { types: [ 'other' ] } );
	eq( c.api.showCategories, true, '"other" still gets the manual category picker' );
	c.api.onType( 'notsure' );
	eq( c.latest().types, [ 'notsure' ], 'one exclusive answer replaces another' );
	eq( c.api.showCategories, false, 'and the picker goes' );
}

battery( 'cascade: a logo belongs to one thing' );
{
	const c = mountCascade( { logo: true, types: [] } );
	eq( c.api.isLogo, true, 'the logo question is asked' );
	c.api.onType( 'coaster' );
	c.api.onType( 'ride' );
	eq( c.latest().types, [ 'ride' ], 'the ride kinds replace each other rather than combine' );
	eq( c.api.typeAnswer, 'A flat ride or other ride', 'and the answer is stated in the logo\'s words' );
	eq( c.api.showPark, true, 'a ride\'s logo still asks the park' );
	c.api.onType( 'company' );
	eq( c.latest().types, [ 'company' ], 'a company replaces the ride' );
	eq( c.api.showCompany, true, 'and asks which company' );
	eq( c.api.showPark, false, 'not which park' );
	c.api.onCompanyChange( { page: 'Six Flags', name: 'Six Flags' } );
	eq( c.latest().company, { page: 'Six Flags', name: 'Six Flags' }, 'the company is kept on the draft' );
}
{
	const c = mountCascade( { types: [ 'coaster' ] } );
	eq( c.api.showCompany, false, 'a photo never asks for a company' );
	c.api.onType( 'ride' );
	eq( c.latest().types, [ 'coaster', 'ride' ], 'and its kinds still combine' );
}

battery( 'cascade: narrowing the kinds strands the rides that lost their kind' );
{
	const c = mountCascade( {
		types: [ 'coaster', 'ride' ],
		rides: [
			{ page: 'Shockwave', type: 'coaster' },
			{ page: 'Buffalo', type: 'ride' },
			{ page: 'A custom one', manual: true },
		],
	} );
	c.api.onType( 'ride' );
	eq( c.latest().rides.map( ( r ) => r.page ), [ 'Shockwave', 'A custom one' ],
		'the ride-kind pick goes; the coaster and the untyped manual add stay' );
}
{
	const c = mountCascade( { types: [ 'coaster' ], rides: [ { page: 'Shockwave', type: 'coaster' } ] } );
	c.api.onType( 'ride' );
	eq( c.latest().rides.map( ( r ) => r.page ), [ 'Shockwave' ],
		'WIDENING the scope strands nothing' );
}

battery( 'cascade: the ride step needs the park question answered' );
{
	const c = mountCascade( { types: [ 'coaster', 'ride' ] } );
	eq( c.api.showRide, false, 'unanswered park → closed' );
	c.props.draft = Object.assign( {}, c.props.draft, { parkNone: true } );
	eq( c.api.showRide, true, '"no park" is an answer → open in wiki-wide search' );
	c.props.draft = Object.assign( {}, c.props.draft, { parkNone: false, parkUnknown: true } );
	eq( c.api.showRide, false, '"not sure where" leaves no roster to pick from' );
}
{
	const c = mountCascade( { types: [ 'park' ] } );
	eq( c.api.rideTypes, [], '"the park itself" scopes no ride search' );
	eq( c.api.showRide, false, 'and never opens the ride step' );
}

battery( 'cascade: the legacy single `type` still reads' );
{
	const c = mountCascade( { type: 'coaster', types: undefined } );
	eq( c.api.isType( 'coaster' ), true, 'the in-place payload shape is understood' );
	eq( c.api.rideTypes, [ 'coaster' ], 'and scopes the search' );
	c.api.onType( 'ride' );
	eq( c.latest().types, [ 'coaster', 'ride' ], 'and can be added to' );
}

/* ================================================== ride picker: grouping */
const RidePicker = loadVue( 'image-wizard-ride-picker.vue' );

async function mountPicker( types, roster ) {
	apiStub._roster = roster;
	const props = vue.reactive( {
		parkPage: 'Drayton Manor', parkNone: false, types, gps: null, rides: [], rideUnknown: false,
	} );
	const api = unwrap( RidePicker.setup( props, { emit: () => {} } ) );
	await tick();
	return { api, props };
}

const ROSTER = [
	{ page: 'Shockwave (Drayton Manor)', name: 'Shockwave', type: 'coaster', statusRank: 1, present: true },
	{ page: 'Buffalo Coaster', name: 'Buffalo Coaster', type: 'ride', statusRank: 1, present: true },
	{ page: 'Splash Canyon', name: 'Splash Canyon', type: 'water slide', statusRank: 1, present: true },
	{ page: 'Mystery Thing', name: 'Mystery Thing', type: null, statusRank: 9, present: true },
];

( async function () {
	battery( 'ride picker: one kind in scope keeps the flat list' );
	{
		const p = await mountPicker( [ 'coaster' ], ROSTER );
		eq( p.api.presentRows.map( ( r ) => r.name ), [ 'Shockwave' ], 'only the coaster' );
		eq( p.api.presentGroups.length, 1, 'a single band…' );
		eq( p.api.presentGroups[ 0 ].label, 'At this park', '…with the heading it has always had' );
		eq( p.api.typeNoun, 'coasters', 'and its own noun' );
	}

	battery( 'ride picker: several kinds split into bands' );
	{
		const p = await mountPicker( [ 'ride', 'coaster' ], ROSTER );
		eq( p.api.presentRows.map( ( r ) => r.name ).sort(), [ 'Buffalo Coaster', 'Shockwave' ],
			'both kinds listed, the water slide excluded' );
		eq( p.api.presentGroups.map( ( g ) => g.label ), [ 'Rides', 'Coasters' ],
			'a band per kind, in the order the contributor ticked them' );
		eq( p.api.presentGroups.map( ( g ) => g.items.map( ( r ) => r.name ) ),
			[ [ 'Buffalo Coaster' ], [ 'Shockwave' ] ], 'each band holds its own' );
		eq( p.api.typeNoun, 'attractions', 'prose collapses to one word rather than listing kinds' );
	}

	battery( 'ride picker: an untyped row is never hidden by a kind scope' );
	{
		const p = await mountPicker( [ 'coaster', 'ride' ], ROSTER );
		// An Images-only custom ride has no kind. It groups last, under "Other",
		// rather than vanishing — it is exactly the row a contributor is looking
		// for when the roster does not have their ride.
		eq( p.api.presentGroups.map( ( g ) => g.label ), [ 'Coasters', 'Rides' ],
			'untyped PRESENT rows are scoped out (they came from a typed table probe)' );
		const p2 = await mountPicker( [], ROSTER );
		eq( p2.api.presentRows.length, 4, 'an empty scope shows everything' );
		eq( p2.api.presentGroups[ 0 ].label, 'At this park', 'and does not split' );
	}

	battery( 'ride picker: a relocated row of unknown kind always shows' );
	{
		const p = await mountPicker( [ 'coaster' ], [
			{ page: 'Gone A', name: 'Gone A', type: 'ride', present: false, statusRank: 6 },
			{ page: 'Gone B', name: 'Gone B', type: null, present: false, statusRank: 6 },
		] );
		eq( p.api.formerlyRows.map( ( r ) => r.name ), [ 'Gone B' ],
			'the typed one is scoped out, the untyped one survives (unchanged rule)' );
	}

	battery( 'ride picker: same-named rides show, and filter by, their titles' );
	{
		// Two rides one park cannot tell apart by name — the qualifier in the title
		// is the whole difference.
		const TWINS = [
			{ page: 'Balloon Race (Morey\'s Piers; opened 1985)', name: 'Balloon Race',
			  type: 'ride', statusRank: 1, present: true },
			{ page: 'Balloon Race (Morey\'s Piers; opened 2004)', name: 'Balloon Race',
			  type: 'ride', statusRank: 1, present: true },
			{ page: 'Sea Serpent', name: 'Sea Serpent', type: 'ride', statusRank: 1, present: true },
		];
		const p = await mountPicker( [ 'ride' ], TWINS );
		eq( p.api.displayName( TWINS[ 0 ] ), 'Balloon Race (Morey\'s Piers; opened 1985)',
			'a repeated name falls back to the full title' );
		eq( p.api.displayName( TWINS[ 2 ] ), 'Sea Serpent',
			'a unique name stays clean — the title would only repeat the park' );

		// The bug this pairs with: the titles are what the contributor can SEE, so
		// typing one of them has to filter to it. Matching name-only emptied the list.
		p.api.search = 'opened 2004';
		await tick();
		eq( p.api.presentRows.map( ( r ) => r.page ), [ 'Balloon Race (Morey\'s Piers; opened 2004)' ],
			'the qualifier the contributor can read is the qualifier they can type' );

		p.api.search = 'balloon';
		await tick();
		eq( p.api.presentRows.length, 2, 'and searching the shared name still finds both' );

		// Folding still applies to the title half of the match, as it did to the name.
		const ACCENTED = [
			{ page: 'Översnurra (Gröna Lund)', name: 'Översnurra', type: 'ride', statusRank: 1, present: true },
			{ page: 'Översnurra (Liseberg)', name: 'Översnurra', type: 'ride', statusRank: 1, present: true },
		];
		const p2 = await mountPicker( [ 'ride' ], ACCENTED );
		p2.api.search = 'grona';
		await tick();
		eq( p2.api.presentRows.map( ( r ) => r.page ), [ 'Översnurra (Gröna Lund)' ],
			'a title match folds too — no diacritics needed to reach it' );
	}

	battery( 'ride picker: a capped search says so' );
	{
		const props = vue.reactive( {
			parkPage: null, parkNone: true, types: [ 'ride' ], gps: null, rides: [], rideUnknown: false,
		} );
		const full = [ { page: 'Carousel (A)', name: 'Carousel', statusRank: 1 } ];
		apiStub._hits = full;
		const api = unwrap( RidePicker.setup( props, { emit: () => {} } ) );
		api.search = 'carousel';
		await new Promise( ( r ) => setTimeout( r, 350 ) );
		eq( api.hitsTruncated, false, 'a complete read says nothing' );

		// The Lua sets this when a read hit its row cap; it rides on the array the
		// api resolves with. Without it a contributor reads a partial list as "my
		// ride is not on the wiki" and adds a duplicate page for one that is.
		const capped = [ { page: 'Carousel (A)', name: 'Carousel', statusRank: 1 } ];
		capped.truncated = true;
		apiStub._hits = capped;
		api.search = 'carouse';
		await new Promise( ( r ) => setTimeout( r, 350 ) );
		eq( api.hitsTruncated, true, 'an overflowing one is surfaced' );
	}

	battery( 'ride picker: the no-park search sends every kind in scope' );
	{
		apiStub._hits = [];
		const props = vue.reactive( {
			parkPage: null, parkNone: true, types: [ 'coaster', 'ride' ], gps: null, rides: [], rideUnknown: false,
		} );
		const api = unwrap( RidePicker.setup( props, { emit: () => {} } ) );
		api.search = 'shock';
		await new Promise( ( r ) => setTimeout( r, 350 ) );  // past the debounce
		eq( apiStub._lastSearch.o.types, [ 'coaster', 'ride' ],
			'both kinds go to the Lua, which scopes server-side (the read is row-capped)' );
	}

	// The operator names a travelling SPELL, so it belongs to the stint that was
	// picked. Deselecting that stint left it behind, and the photo published an
	// `operator=` naming a showman for a ride it no longer tagged.
	battery( 'ride picker: the showman leaves with the stint that brought him' );
	{
		const patches = [];
		const props = vue.reactive( {
			parkPage: null, parkNone: true, types: [ 'ride' ], gps: null,
			rides: [], rideUnknown: false,
		} );
		const p = unwrap( RidePicker.setup( props, {
			emit: ( e, patch ) => { patches.push( patch ); props.rides = patch.rides; },
		} ) );
		const stint = { page: 'Speed Buzz', name: 'Speed Buzz', key: 'i7', operator: 'John Wheatley' };

		p.toggleHit( stint );
		eq( patches[ 0 ].operator, 'John Wheatley', 'picking the stint carries its showman' );

		p.toggleHit( stint );
		eq( patches[ 1 ].rides, [], 'deselecting drops the ride…' );
		eq( patches[ 1 ].operator, null, '…and the showman goes with it' );

		// Two stints picked, one dropped: the survivor keeps its own.
		props.rides = [];
		p.toggleHit( stint );
		p.toggleHit( { page: 'Waltzer', name: 'Waltzer', key: 'i9', operator: 'Oscar Bruch' } );
		p.toggleHit( stint );
		const last = patches[ patches.length - 1 ];
		eq( last.rides.length, 1, 'one stint survives' );
		eq( last.operator, 'Oscar Bruch', 'and it is that one\'s showman that stands' );

		p.clearAll();
		eq( patches[ patches.length - 1 ].operator, null, '"start again" clears it too' );
		p.setUnsure();
		eq( patches[ patches.length - 1 ].operator, null, 'so does "not sure which ride"' );
	}

	battery( 'ride picker: earlier owners are fetched per attraction, on demand' );
	{
		// The real shape: three same-named travelling rides, one of which has past
		// spells. A stint that kept the ride's name records no Name of its own, so
		// no name search can reach it — only this disclosure can.
		const SHOW_TIME = 'Show Time (Frans van de Wiel)';
		apiStub._installCalls = [];
		apiStub._installFail = false;
		apiStub._installs = { [ SHOW_TIME ]: [ {
			page: SHOW_TIME, name: 'Show Time', formerName: true,
			operator: 'Joseph Manning Jnr. (UK)',
			key: SHOW_TIME + '||Joseph Manning Jnr. (UK)', type: 'ride',
		} ] };
		apiStub._hits = [
			{ page: SHOW_TIME, name: 'Show Time', type: 'ride',
			  operator: 'Frans van de Wiel (Netherlands)', hasPast: true,
			  key: SHOW_TIME + '||Frans van de Wiel (Netherlands)' },
			{ page: 'Show Time (Freddie Ward)', name: 'Show Time', type: 'ride',
			  operator: 'Freddie Ward (UK)', key: 'Show Time (Freddie Ward)||Freddie Ward (UK)' },
		];
		const props = vue.reactive( {
			parkPage: null, parkNone: true, types: [ 'ride' ], gps: null, rides: [], rideUnknown: false,
		} );
		let last = null;
		const api = unwrap( RidePicker.setup( props, { emit: ( _e, p ) => { last = p; } } ) );
		api.search = 'Show Time';
		await new Promise( ( r ) => setTimeout( r, 350 ) );  // past the debounce

		eq( apiStub._installCalls, [], 'nothing is fetched until a row is opened' );
		eq( api.isOpen( apiStub._hits[ 0 ] ), false, 'and every row starts closed' );
		eq( api.stintToggleLabel( apiStub._hits[ 0 ] ), 'Earlier owners', 'the closed label' );

		api.toggleStints( apiStub._hits[ 0 ] );
		await tick();
		eq( apiStub._installCalls, [ SHOW_TIME ], 'opening asks for that ONE attraction' );
		eq( api.stintsFor( apiStub._hits[ 0 ] ).map( ( s ) => s.operator ),
			[ 'Joseph Manning Jnr. (UK)' ], 'and gets the spell the search could not see' );
		eq( api.stintsFor( apiStub._hits[ 1 ] ), [], 'the other row is unaffected' );
		eq( api.stintToggleLabel( apiStub._hits[ 0 ] ), 'Hide earlier owners', 'the open label' );

		// Picking a spell files the photo to that era, not to where the ride is now.
		api.toggleHit( api.stintsFor( apiStub._hits[ 0 ] )[ 0 ] );
		eq( last.rides[ 0 ].operator, 'Joseph Manning Jnr. (UK)', 'the stint\'s showman goes with it' );
		eq( last.operator, 'Joseph Manning Jnr. (UK)', 'and the cascade takes it too' );
		eq( last.rides[ 0 ].key, SHOW_TIME + '||Joseph Manning Jnr. (UK)',
			'identified per installation — the page alone repeats' );

		// Closing and re-opening must not re-query: a page's past does not change
		// while the dialog is up.
		api.toggleStints( apiStub._hits[ 0 ] );
		eq( api.isOpen( apiStub._hits[ 0 ] ), false, 'closes' );
		api.toggleStints( apiStub._hits[ 0 ] );
		await tick();
		eq( apiStub._installCalls, [ SHOW_TIME ], 're-opening serves the cached list' );

		// A new search closes every disclosure — the rows beneath are gone.
		api.search = 'Waltzer';
		await new Promise( ( r ) => setTimeout( r, 350 ) );
		eq( api.isOpen( apiStub._hits[ 0 ] ), false, 'a new search closes what was open' );
	}
	{
		// Euro Coaster: the search matched two past stints itself (one by Name, one
		// by Owner), so they arrive as rows of their own beside the present one.
		// Opening the present row must not list them again, and the stint rows —
		// same page — must not render the disclosure beneath themselves.
		const EURO = 'Euro Coaster (South Sabahiya Park)';
		const funland = { page: EURO, name: 'Euro Coaster', formerName: true, type: 'coaster',
			park: 'Funland Theme Park', parkPage: 'Funland Theme Park', key: EURO + '|Funland Theme Park|' };
		const asia = { page: EURO, name: 'Euro Coaster', formerName: true, type: 'coaster',
			operator: 'Euro Rides Asia', key: EURO + '||Euro Rides Asia' };
		const storage = { page: EURO, name: 'Euro Coaster', formerName: true, type: 'coaster',
			operator: 'Somebody Else', key: EURO + '||Somebody Else' };
		apiStub._installCalls = [];
		apiStub._installFail = false;
		apiStub._installs = { [ EURO ]: [ funland, asia ] };
		apiStub._hits = [
			{ page: EURO, name: 'Euro Coaster', type: 'coaster', hasPast: true,
			  park: 'South Sabahiya Park', parkPage: 'South Sabahiya Park', key: EURO + '|South Sabahiya Park|' },
			Object.assign( {}, funland ), Object.assign( {}, asia ),
		];
		const props = vue.reactive( {
			parkPage: null, parkNone: true, types: [ 'coaster' ], gps: null, rides: [], rideUnknown: false,
		} );
		const api = unwrap( RidePicker.setup( props, { emit: () => {} } ) );
		api.search = 'Euro';
		await new Promise( ( r ) => setTimeout( r, 350 ) );
		await tick();
		eq( apiStub._installCalls, [ EURO ], 'a page with a matched stint is fetched up front' );
		eq( api.showStintToggle( apiStub._hits[ 0 ] ), false,
			'and offers no toggle when the results already hold its whole past' );
		eq( api.showStintToggle( apiStub._hits[ 1 ] ), false, 'a stint row never carries one' );
		api.toggleStints( apiStub._hits[ 0 ] );
		eq( api.isOpen( apiStub._hits[ 1 ] ), false, 'nor opens under one' );

		// A fresh picker: a page's stints are cached for the dialog's lifetime.
		apiStub._installCalls = [];
		apiStub._installs = { [ EURO ]: [ funland, asia, storage ] };
		const api2 = unwrap( RidePicker.setup( props, { emit: () => {} } ) );
		api2.search = 'Euro';
		await new Promise( ( r ) => setTimeout( r, 350 ) );
		await tick();
		eq( api2.showStintToggle( apiStub._hits[ 0 ] ), true, 'a spell the search missed keeps the toggle' );
		api2.toggleStints( apiStub._hits[ 0 ] );
		eq( api2.stintsFor( apiStub._hits[ 0 ] ).map( ( s ) => s.key ), [ storage.key ],
			'and only that spell is listed' );
		eq( apiStub._installCalls, [ EURO ], 'opening reuses the prefetch' );

		// A failed prefetch falls back to the plain on-demand toggle.
		apiStub._installCalls = [];
		apiStub._installFail = true;
		const api3 = unwrap( RidePicker.setup( props, { emit: () => {} } ) );
		api3.search = 'Euro';
		await new Promise( ( r ) => setTimeout( r, 350 ) );
		await tick();
		eq( api3.showStintToggle( apiStub._hits[ 0 ] ), true, 'a failed prefetch still offers the toggle' );
		apiStub._installFail = false;
	}
	{
		// A failed read must not cache an empty past, or the row would claim
		// forever that the ride never moved.
		apiStub._installCalls = [];
		apiStub._installs = {};
		apiStub._installFail = true;
		apiStub._hits = [];
		const props = vue.reactive( {
			parkPage: null, parkNone: true, types: [ 'ride' ], gps: null, rides: [], rideUnknown: false,
		} );
		const api = unwrap( RidePicker.setup( props, { emit: () => {} } ) );
		const row = { page: 'Some Ride', name: 'Some Ride', hasPast: true, key: 'k' };
		api.toggleStints( row );
		await tick();
		await tick();
		eq( api.stintsFor( row ), [], 'nothing to show' );
		api.toggleStints( row );   // close
		apiStub._installFail = false;
		apiStub._installs = { 'Some Ride': [ { page: 'Some Ride', name: 'Some Ride', formerName: true, key: 'k2' } ] };
		api.toggleStints( row );   // re-open
		await tick();
		eq( apiStub._installCalls, [ 'Some Ride', 'Some Ride' ], 're-opening retries after a failure' );
		eq( api.stintsFor( row ).length, 1, 'and shows the spells the second time' );
	}

	battery( 'ride picker: the roster search ignores accents' );
	{
		// Rulantica's slides are the case that prompted this: a contributor on a
		// UK keyboard types "overs" and must still reach "Översnurra".
		const RULANTICA = [
			{ page: 'Översnurra', name: 'Översnurra', type: 'water slide', statusRank: 1, present: true },
			{ page: 'Överstor', name: 'Överstor', type: 'water slide', statusRank: 1, present: true },
			{ page: 'Svalgurgel', name: 'Svalgurgel', type: 'water slide', statusRank: 1, present: true },
			{ page: 'Rødhætte', name: 'Rødhætte', type: 'water slide', statusRank: 1, present: true },
		];
		const p = await mountPicker( [ 'water slide' ], RULANTICA );
		const names = () => p.api.presentRows.map( ( r ) => r.name ).sort();

		p.api.search = 'overs';
		eq( names(), [ 'Överstor', 'Översnurra' ].sort(), 'unaccented input finds the accented names' );
		p.api.search = 'Övers';
		eq( names(), [ 'Överstor', 'Översnurra' ].sort(), 'and the accent typed in full still works' );
		p.api.search = 'rodh';
		eq( names(), [ 'Rødhætte' ], 'ø folds too, though NFD leaves it whole' );
		p.api.search = 'haet';
		eq( names(), [ 'Rødhætte' ], 'æ expands to the two letters a contributor would type' );
		p.api.search = 'gurgel';
		eq( names(), [ 'Svalgurgel' ], 'an unaccented name is unaffected' );
		p.api.search = 'zzz';
		eq( names(), [], 'and a real non-match still misses' );
	}

	battery( 'ride picker: a picked row carries its kind' );
	{
		const props = vue.reactive( {
			parkPage: 'Drayton Manor', parkNone: false, types: [ 'coaster', 'ride' ],
			gps: null, rides: [], rideUnknown: false,
		} );
		let last = null;
		const api = unwrap( RidePicker.setup( props, { emit: ( _e, p ) => { last = p; } } ) );
		await tick();
		api.toggle( { page: 'Shockwave', name: 'Shockwave', type: 'coaster' } );
		eq( last.rides[ 0 ].type, 'coaster', 'so the cascade can strand it if the kind is unticked' );
		api.toggle( { page: 'Custom', name: 'Custom', manual: true } );
		eq( last.rides[ 0 ].type, undefined, 'a manual add stays untyped — a guess there would drop it wrongly' );
	}

	/* ============================================== subject stage: the rules */
	const SubjectStage = loadVue( 'image-wizard-subject-stage.vue' );

	function mountStage( files ) {
		const props = vue.reactive( { files } );
		const patches = [];
		const api = unwrap( SubjectStage.setup( props, { emit: ( e, p ) => { if ( e === 'apply' ) { patches.push( p ); } } } ) );
		return { api, props, patches };
	}

	battery( 'subject stage: completeness with several kinds' );
	{
		const s = mountStage( [ { id: 1, subject: {} } ] );
		const complete = ( subject ) => s.api.isComplete( { subject } );
		eq( complete( { types: [ 'coaster', 'ride' ] } ), false, 'kinds alone are not enough' );
		eq( complete( { types: [ 'coaster', 'ride' ], park: { page: 'Drayton Manor' } } ), false,
			'a park alone is not enough' );
		eq( complete( { types: [ 'coaster', 'ride' ], park: { page: 'Drayton Manor' },
			rides: [ { page: 'Shockwave' } ] } ), true,
			'ONE named ride finishes the photo, however many kinds are ticked' );
		eq( complete( { types: [ 'coaster', 'ride' ], park: { page: 'Drayton Manor' }, rideUnknown: true } ), true,
			'or an explicit "not sure which"' );
		eq( complete( { types: [ 'park' ], park: { page: 'Drayton Manor' } } ), true, 'a park photo is unchanged' );
		eq( complete( { types: [ 'park' ], parkNone: true } ), false,
			'"the park itself" with no park is still not a subject' );
		eq( complete( { type: 'coaster', park: { page: 'X' }, rides: [ { page: 'Y' } ] } ), true,
			'the legacy single-type shape still completes' );
		eq( complete( { types: [] } ), false, 'unanswered' );
	}

	battery( 'subject stage: logos' );
	{
		const s = mountStage( [ { id: 1, subject: {} } ] );
		const complete = ( subject ) => s.api.isComplete( { subject } );
		eq( complete( { logo: true, types: [ 'company' ] } ), false, 'a company\'s logo needs the company' );
		eq( complete( { logo: true, types: [ 'company' ], company: { page: 'Six Flags' } } ), true, 'and is then done' );
		eq( complete( { logo: true, types: [ 'park' ], park: { page: 'Loro Parque' } } ), true, 'a park\'s logo needs the park' );
		eq( complete( { logo: true, types: [ 'coaster' ], park: { page: 'X' } } ), false, 'a ride\'s logo needs the ride' );
		eq( s.api.tagLabel( { subject: { logo: true, types: [ 'park' ], park: { page: 'Loro Parque' } } } ),
			'Loro Parque logo', 'the gallery card says it is a logo' );
		eq( s.api.tagLabel( { subject: { logo: true } } ), 'Untagged logo', 'even before it is tagged' );
	}
	{
		// An untagged logo and an untagged photo look alike to the key, unless
		// the key says which is which. Grouping them would ask one question of both.
		const s = mountStage( [
			{ id: 1, subject: { logo: true } },
			{ id: 2, subject: undefined },
			{ id: 3, subject: { logo: true } }
		] );
		s.api.toggleSelect( 1 );
		s.api.toggleSelect( 2 );
		eq( s.api.selectedIds, [ 2 ], 'tapping a photo after a logo switches rather than groups' );
		s.api.toggleSelect( 1 );
		s.api.toggleSelect( 3 );
		eq( s.api.selectedIds, [ 1, 3 ], 'two logos group' );
		s.api.selectUntagged();
		eq( s.api.selectedIds, [ 1, 3 ], 'select-all-untagged takes one kind at a time' );
		eq( s.api.untaggedPick.length, 2, 'and its count says so' );
		eq( s.api.parkless.map( ( f ) => f.id ), [ 2 ], 'set-a-park-for-all leaves logos alone' );
	}
	{
		const s = mountStage( [ { id: 1, subject: { logo: true } } ] );
		s.api.onCascadeUpdate( Object.assign( {}, s.api.draft, { types: [ 'company' ], company: { page: 'Lego', name: 'Lego' } } ) );
		const out = s.patches[ s.patches.length - 1 ][ 0 ].subject;
		eq( out.logo, true, 'a re-tag keeps the logo flag' );
		eq( out.company, { page: 'Lego', name: 'Lego' }, 'and the company' );
		s.api.onCascadeUpdate( Object.assign( {}, s.api.draft, { types: [ 'park' ], park: { page: 'Legoland Windsor' } } ) );
		eq( s.patches[ s.patches.length - 1 ][ 0 ].subject.company, null, 'a company no longer chosen is dropped' );
	}

	// The file-page editor has its own category field and "Suggested" chips, both
	// writing straight onto the photo's subject while this stage is mounted. The
	// draft is otherwise seeded once — selectedIds never changes there (one
	// synthetic record, no gallery to tap) — so it kept the page's original list
	// and the next cascade edit wrote that back over the additions.
	battery( 'subject stage: a category added from outside is not undone' );
	{
		const s = mountStage( [ { id: 1, subject: {
			types: [ 'coaster' ], type: 'coaster',
			park: { page: 'Alton Towers', name: 'Alton Towers' },
			rides: [ { page: 'Nemesis (Alton Towers)', name: 'Nemesis' } ],
			categories: [ 'Alton Towers' ]
		} } ] );
		eq( s.api.draft.categories, [ 'Alton Towers' ], 'the draft seeds from the record' );

		// The host adds one — exactly what image-doc-editor's onCategories does.
		s.props.files = [ Object.assign( {}, s.props.files[ 0 ], {
			subject: Object.assign( {}, s.props.files[ 0 ].subject, {
				categories: [ 'Alton Towers', 'Nemesis (Alton Towers)' ]
			} )
		} ) ];
		await tick();
		eq( s.api.draft.categories, [ 'Alton Towers', 'Nemesis (Alton Towers)' ],
			'the draft follows it' );

		// …and the next cascade edit writes the ADDED list back, not the seed.
		s.api.onCascadeUpdate( { types: [ 'coaster', 'ride' ] } );
		eq( s.patches[ s.patches.length - 1 ][ 0 ].subject.categories,
			[ 'Alton Towers', 'Nemesis (Alton Towers)' ],
			'so touching the cascade no longer silently reverts the addition' );
	}
	{
		// The other half of the rule: only categories are re-seeded. A full reload
		// would undo the cascade's deliberate park/ride retention — the draft keeps
		// a park across a Coaster → Other → Coaster round-trip while the STORED
		// subject has it projected away.
		const s = mountStage( [ { id: 1, subject: {
			types: [ 'coaster' ], park: { page: 'Alton Towers' }, rides: [], categories: []
		} } ] );
		s.api.onCascadeUpdate( { types: [ 'other' ] } );
		const stored = s.patches[ s.patches.length - 1 ][ 0 ].subject;
		eq( stored.park, null, '"Other" projects the park away on write' );
		s.props.files = [ { id: 1, subject: stored } ];
		await tick();
		eq( s.api.draft.park, { page: 'Alton Towers' },
			'but the draft still holds it, so toggling back restores it' );
	}

	battery( 'subject stage: the projection on write' );
	{
		const s = mountStage( [ { id: 1, subject: { types: [ 'coaster', 'ride' ], park: { page: 'Drayton Manor' } } } ] );
		s.api.onCascadeUpdate( {
			types: [ 'coaster', 'ride' ], park: { page: 'Drayton Manor' },
			rides: [ { page: 'Shockwave', type: 'coaster' } ], rideUnknown: false, categories: [ 'Junk' ],
		} );
		const subj = s.patches[ s.patches.length - 1 ][ 0 ].subject;
		eq( subj.types, [ 'coaster', 'ride' ], 'both kinds stored' );
		eq( subj.type, null, 'and no misleading single one' );
		eq( subj.rides.map( ( r ) => r.page ), [ 'Shockwave' ], 'the ride survives' );
		eq( subj.categories, [ 'Junk' ], 'manual categories survive a non-"other" photo — the Details stage offers them on any photo, and the file-page editor seeds them with the page\'s existing ones' );
	}
	{
		// Type labels the cascade has no button for (the backfill's `Logo`) ride
		// through the projection untouched, so saving an edited subject cannot
		// delete a fact the editor never offered to change.
		const s = mountStage( [ { id: 1, subject: { types: [ 'coaster' ], extraTypes: [ 'Logo' ], park: { page: 'X' }, rides: [ { page: 'Y' } ] } } ] );
		s.api.onCascadeUpdate( { types: [ 'coaster' ], extraTypes: [ 'Logo' ], park: { page: 'X' }, rides: [ { page: 'Y' } ] } );
		const subj = s.patches[ s.patches.length - 1 ][ 0 ].subject;
		eq( subj.extraTypes, [ 'Logo' ], 'an unrecognised type label survives the projection' );
	}
	{
		const s = mountStage( [ { id: 1, subject: {} } ] );
		s.api.onCascadeUpdate( { types: [ 'coaster' ], park: { page: 'X' }, rides: [ { page: 'Y' } ] } );
		const subj = s.patches[ s.patches.length - 1 ][ 0 ].subject;
		eq( subj.type, 'coaster', 'a one-kind photo still writes the single shape, unchanged' );
		eq( subj.types, [ 'coaster' ], 'alongside the list' );
	}

	battery( 'subject stage: the gallery tag label' );
	{
		const s = mountStage( [ { id: 1, subject: {} } ] );
		const label = ( subject ) => s.api.tagLabel( { subject } );
		eq( label( { types: [ 'coaster', 'ride' ], rides: [ { name: 'Shockwave' }, { name: 'Buffalo' } ] } ),
			'Shockwave, Buffalo', 'named rides win, as before' );
		eq( label( { types: [ 'coaster' ], rideUnknown: true } ), 'Unidentified Coaster', 'one kind, unnamed' );
		eq( label( { types: [ 'coaster', 'ride' ], rideUnknown: true, park: { page: 'Drayton Manor' } } ),
			'Drayton Manor', 'several kinds unnamed falls back to the park, not a compound noun' );
		eq( label( { types: [ 'coaster', 'ride' ] } ), 'Coaster + Ride', 'kinds alone read as a mix' );
		eq( label( { type: 'park', park: { page: 'Drayton Manor' } } ), 'Drayton Manor', 'legacy shape' );
	}

	/* ======================================== upload stage: the same link twice */
	const UploadStage = loadVue( 'image-wizard-upload-stage.vue' );

	function mountUpload( files, pendingAlbum, embedded ) {
		const props = vue.reactive( {
			files: files || [], remaining: apiStub.MAX_QUEUE,
			pendingAlbum: pendingAlbum || null, embedded: !!embedded, incoming: [], incomingUrls: [],
		} );
		const emitted = [];
		// Stand in for main: an accepted record joins the queue the stage reads,
		// and a patch is merged onto it the way patchFiles does.
		const api = unwrap( UploadStage.setup( props, {
			emit: ( e, payload ) => {
				emitted.push( e );
				if ( e === 'add-files' ) { props.files = [ ...props.files, ...payload ]; }
				if ( e === 'update' ) {
					const patch = new Map( payload.map( ( u ) => [ u.id, u ] ) );
					props.files = props.files.map( ( f ) => (
						patch.has( f.id ) ? Object.assign( {}, f, patch.get( f.id ) ) : f ) );
				}
			},
		} ) );
		return { api, props, emitted, continued: () => emitted.filter( ( e ) => e === 'continue' ).length };
	}
	// A File as the stage sees one — it only ever reads name / type / size before
	// the bytes reach the stash.
	function pick( name, type, size ) {
		return { name: name, type: type || 'image/jpeg', size: size || 1024 };
	}
	function drop( u, files ) { u.api.onDrop( { dataTransfer: { files: files } } ); }
	async function paste( u, url ) {
		u.api.urlDraft = url;
		u.api.submitUrl();
		await tick();
		await tick();
	}
	// What /imagefetch hands back for a single photo: bytes plus the metadata
	// header, whose `sourceUrl` is the CANONICAL address it resolved the paste to.
	function photo( canonical, title ) {
		return {
			kind: 'item',
			blob: new Blob( [ 'bytes' ], { type: 'image/jpeg' } ),
			metadata: {
				suggestedFileName: title + '.jpg', title: title,
				source: 'Flickr', sourceUrl: canonical, author: 'Someone',
			},
		};
	}

	const FLICKR = 'https://www.flickr.com/photos/someone/123';
	apiStub._remote = {
		[ FLICKR ]: photo( FLICKR, 'Shockwave' ),
		// A second address for the SAME photo — an album-scoped Flickr link.
		'https://flic.kr/p/aBcDeF': photo( FLICKR, 'Shockwave' ),
		'https://www.flickr.com/photos/someone/456': photo( 'https://www.flickr.com/photos/someone/456', 'Buffalo' ),
	};

	battery( 'upload stage: a link already in the batch is refused' );
	{
		apiStub._fetches = [];
		const u = mountUpload();
		await paste( u, FLICKR );
		eq( u.props.files.length, 1, 'the first paste queues the photo' );
		eq( u.api.urlError, '', 'and says nothing' );

		await paste( u, FLICKR );
		eq( u.props.files.length, 1, 'pasting it again adds nothing' );
		eq( u.api.urlError, 'That photo is already in the queue, as “Shockwave”.', 'and names the row it clashes with' );
		eq( apiStub._fetches.length, 1, 'refused before the fetch — no second round-trip' );
		eq( u.api.urlDraft, FLICKR, 'the draft stays put so the paste is still visible' );

		// Same address, spelled differently. Scheme, www. and a trailing slash
		// are noise; the photo is the one already queued.
		await paste( u, 'http://flickr.com/photos/someone/123/' );
		eq( u.props.files.length, 1, 'a scheme/www./slash variant is the same link' );
		eq( apiStub._fetches.length, 1, 'still no fetch spent' );
	}

	battery( 'upload stage: a "From link" run takes single photos, never an album' );
	{
		apiStub._fetches = [];
		const ALBUM = 'https://www.flickr.com/photos/someone/albums/789';
		apiStub._remote[ ALBUM ] = { kind: 'collection', items: [ { url: FLICKR, title: 'Shockwave' } ] };
		const u = mountUpload( [], null, true );
		u.props.linkEntry = true;
		await paste( u, ALBUM );
		eq( u.emitted.indexOf( 'add-album' ), -1, 'an album is not handed to a Cull stage this run lacks' );
		eq( u.api.urlError, 'That’s an album or category. Link to each photo on its own instead.', 'and says what to do instead' );
		await paste( u, FLICKR );
		eq( u.props.files.length, 1, 'a single photo still queues' );
		eq( u.continued(), 0, 'and waits for Continue, so more links can follow' );
		delete apiStub._remote[ ALBUM ];
	}

	battery( 'upload stage: a different address for a queued photo is refused too' );
	{
		apiStub._fetches = [];
		const u = mountUpload();
		await paste( u, FLICKR );
		await paste( u, 'https://flic.kr/p/aBcDeF' );
		eq( apiStub._fetches.length, 2, 'this one can only be caught by fetching it' );
		eq( u.props.files.length, 1, 'but the canonical URL matches, so it never queues' );
		eq( u.api.urlError, 'That photo is already in the queue, as “Shockwave”.', 'same refusal' );
	}

	battery( 'upload stage: a genuinely new link still gets through' );
	{
		apiStub._fetches = [];
		// A local pick carries no sourceUrl at all — it must not swallow the link.
		const u = mountUpload( [ { id: 'l1', kind: 'file', name: 'DSC_0001.jpg', stashState: 'queued' } ] );
		await paste( u, FLICKR );
		await paste( u, 'https://www.flickr.com/photos/someone/456' );
		eq( u.props.files.length, 3, 'both photos queue alongside the local pick' );
		eq( u.api.urlError, '', 'and nothing is refused' );
	}

	battery( 'upload stage: re-pasting the pending album is refused' );
	{
		apiStub._fetches = [];
		const u = mountUpload( [], { url: 'https://www.flickr.com/photos/someone/albums/72157', candidates: [ {}, {} ] } );
		await paste( u, 'https://flickr.com/photos/someone/albums/72157/' );
		eq( u.api.urlError, 'That album is already waiting below.', 'the album card below is the same import' );
		eq( apiStub._fetches.length, 0, 'and no fetch is spent re-resolving it' );
	}

	// Only one album card is ever rendered and add-album REPLACES what is
	// pending, so a second album used to discard the first one's candidate list
	// with nothing said. (The check above only catches a re-paste of the same
	// album.)
	battery( 'upload stage: a DIFFERENT album does not silently replace the pending one' );
	{
		apiStub._fetches = [];
		const OTHER = 'https://www.flickr.com/photos/someone/albums/99999';
		apiStub._remote[ OTHER ] = { kind: 'collection', items: [ { url: 'a' }, { url: 'b' } ] };
		const u = mountUpload( [], { url: 'https://www.flickr.com/photos/someone/albums/72157', candidates: [ {}, {} ] } );
		await paste( u, OTHER );
		eq( u.emitted.indexOf( 'add-album' ), -1, 'the pending album is not replaced' );
		eq( /one album at a time/.test( u.api.urlError ), true, 'and the refusal says what to do instead' );
	}

	/* ============= upload stage: a refused pick has to hold the stage ====== */
	// Pre-flight refusals (empty / oversize / unaccepted extension) never reach
	// the stash, so none of the duplicate/error/auth lists sees them. In an
	// EMBEDDED run this stage is invisible unless it holds — which meant a photo
	// refused on the way in vanished without a word, and a drop where everything
	// was refused walked the user through Details to an empty Finish.
	const HUGE = 64 * 1024 * 1024;

	battery( 'upload stage: an oversize in-place drop is not waved through' );
	{
		const u = mountUpload( [], null, true );
		drop( u, [ pick( 'huge.jpg', 'image/jpeg', HUGE ) ] );
		eq( u.props.files.length, 0, 'nothing queues — it was refused before the stash' );
		eq( u.api.rejected.length, 1, 'and the refusal is recorded' );
		eq( /The limit is/.test( u.api.rejected[ 0 ].message ), true, 'with the reason spelled out' );

		await u.api.startStash();
		eq( u.continued(), 0, 'the stage does NOT emit continue' );
		eq( u.api.reviewing, true, 'it holds, so the message is on screen' );
		eq( u.api.canProceed, false, 'and there is nothing to proceed with' );
	}

	battery( 'upload stage: a refusal alongside a good photo still holds' );
	{
		const stashed = apiStub.stashFile;
		apiStub.stashFile = () => Promise.resolve( { filekey: 'k1', duplicates: null, duplicateArchive: null } );
		apiStub.stashImageInfo = () => Promise.resolve( null );
		try {
			const u = mountUpload( [], null, true );
			drop( u, [ pick( 'good.jpg' ), pick( 'huge.jpg', 'image/jpeg', HUGE ) ] );
			eq( u.props.files.length, 1, 'only the good one queues' );
			eq( u.api.rejected.length, 1, 'the other is named as refused' );

			await u.api.startStash();
			eq( u.continued(), 0, 'the good photo alone is not a reason to move on silently' );
			eq( u.api.reviewing, true, 'the stage holds so the refusal can be read' );
			eq( u.api.canProceed, true, 'but Continue is available — one photo did survive' );

			u.api.proceedFromReview();
			eq( u.continued(), 1, 'and taking it moves on' );
			eq( u.api.rejected.length, 0, 'with the read refusals cleared behind it' );
		} finally {
			apiStub.stashFile = stashed;
			delete apiStub.stashImageInfo;
		}
	}

	battery( 'upload stage: the full wizard is not given a second click' );
	{
		const stashed = apiStub.stashFile;
		apiStub.stashFile = () => Promise.resolve( { filekey: 'k1', duplicates: null, duplicateArchive: null } );
		apiStub.stashImageInfo = () => Promise.resolve( null );
		try {
			// Not embedded: the refusal has been on screen since the drop, and the
			// queue shows what got through, so the gate stays out of the way.
			const u = mountUpload( [], null, false );
			drop( u, [ pick( 'good.jpg' ), pick( 'huge.jpg', 'image/jpeg', HUGE ) ] );
			eq( u.api.rejected.length, 1, 'the refusal is recorded and rendered' );
			await u.api.startStash();
			eq( u.continued(), 1, 'but it does not hold a stage the user is already looking at' );
		} finally {
			apiStub.stashFile = stashed;
			delete apiStub.stashImageInfo;
		}
	}

	battery( 'upload stage: a clean batch is still waved straight through' );
	{
		const stashed = apiStub.stashFile;
		apiStub.stashFile = () => Promise.resolve( { filekey: 'k1', duplicates: null, duplicateArchive: null } );
		apiStub.stashImageInfo = () => Promise.resolve( null );
		try {
			const u = mountUpload( [], null, true );
			drop( u, [ pick( 'good.jpg' ) ] );
			await u.api.startStash();
			eq( u.api.rejected.length, 0, 'nothing was refused' );
			eq( u.continued(), 1, 'so the stage passes through without ever being seen' );
			eq( u.api.reviewing, false, 'and does not hold' );
		} finally {
			apiStub.stashFile = stashed;
			delete apiStub.stashImageInfo;
		}
	}

	/* ========== upload stage: links handed over by another site (?iw-url=) == */
	// The same path a paste takes, but for a list nobody typed into a box: every
	// refusal has to be NAMED in `rejected`, since an embedded run has no link box
	// to show urlError under.
	battery( 'upload stage: handed-over links queue in the order given' );
	{
		apiStub._fetches = [];
		const SLOW = 'https://www.flickr.com/photos/someone/slow';
		// Resolves last, so a queue built in completion order would put it second.
		const realFetch = apiStub.fetchRemote;
		apiStub.fetchRemote = ( url ) => url === SLOW ?
			new Promise( ( r ) => setTimeout( () => r( photo( SLOW, 'Slow one' ) ), 5 ) ) :
			realFetch( url );
		try {
			const u = mountUpload( [], null, true );
			await u.api.addRemoteUrls( [ SLOW, 'https://www.flickr.com/photos/someone/456' ] );
			eq( u.props.files.map( ( f ) => f.name ), [ 'Slow one', 'Buffalo' ], 'queue order is link order, not arrival order' );
			eq( u.props.files.map( ( f ) => f.kind ), [ 'url', 'url' ], 'each is a fetched photo' );
			eq( u.props.files[ 0 ].sourceUrl, SLOW, 'carrying the link it came from' );
			eq( u.api.rejected, [], 'nothing refused' );
			eq( u.api.fetchingBatch, false, 'and the fetch progress has cleared' );
		} finally {
			apiStub.fetchRemote = realFetch;
		}
	}

	battery( 'upload stage: every handed-over refusal is named' );
	{
		apiStub._fetches = [];
		const ALBUM = 'https://www.flickr.com/photos/someone/albums/1';
		apiStub._remote[ ALBUM ] = { kind: 'collection', items: [ { url: FLICKR, title: 'Shockwave' } ] };
		const u = mountUpload( [], null, true );
		await u.api.addRemoteUrls( [
			'javascript:alert(1)',
			FLICKR,
			'https://flic.kr/p/aBcDeF',              // same photo as FLICKR, only knowable after the fetch
			ALBUM,
			'https://www.flickr.com/photos/someone/404',   // no stub: the fetch rejects
		] );
		eq( u.props.files.map( ( f ) => f.name ), [ 'Shockwave' ], 'only the one good photo queues' );
		const why = Object.fromEntries( u.api.rejected.map( ( r ) => [ r.name, r.message ] ) );
		eq( u.api.rejected.length, 4, 'the other four are each named' );
		eq( why[ 'javascript:alert(1)' ], 'Only web (http or https) links can be imported.', 'a script URL never reaches the fetch' );
		eq( apiStub._fetches.includes( 'javascript:alert(1)' ), false, '…confirmed' );
		// Which check names it depends on timing: this harness applies add-files to
		// props.files at once, where real Vue only does on main's next render (the
		// case the batch list exists for). Either way it must not queue.
		eq( /^That photo is already in the queue/.test( why[ 'https://flic.kr/p/aBcDeF' ] ), true,
			'a second address for a photo in the same batch' );
		eq( /album or category/.test( why[ ALBUM ] ), true, 'an album is refused rather than half-imported' );
		eq( why[ 'https://www.flickr.com/photos/someone/404' ], 'no stub for https://www.flickr.com/photos/someone/404',
			'a failed fetch says what the fetch service said' );
	}
	{
		// Real Vue: main's re-render hasn't reached props.files yet when the batch
		// queues its second photo, so only the batch's own list can catch it.
		const props = vue.reactive( {
			files: [], remaining: apiStub.MAX_QUEUE, pendingAlbum: null, embedded: true, incoming: [], incomingUrls: [],
		} );
		const added = [];
		const s = unwrap( UploadStage.setup( props, {
			emit: ( e, payload ) => { if ( e === 'add-files' ) { added.push( ...payload ); } },
		} ) );
		await s.addRemoteUrls( [ FLICKR, 'https://flic.kr/p/aBcDeF' ] );
		eq( added.length, 1, 'with props lagging, the second address still doesn\'t queue' );
		eq( s.rejected[ 0 ] && s.rejected[ 0 ].message, 'That photo is already in the queue.', 'the batch check names it' );
	}
	{
		// The ceiling is checked before any fetch, like a local pick's.
		apiStub._fetches = [];
		const u = mountUpload( [], null, true );
		u.props.remaining = 1;
		await u.api.addRemoteUrls( [ FLICKR, 'https://www.flickr.com/photos/someone/456' ] );
		eq( u.props.files.length, 1, 'one slot, one photo' );
		eq( apiStub._fetches.length, 1, 'the surplus link is never fetched' );
		eq( /photo limit/.test( u.api.rejected[ 0 ].message ), true, 'and is named as over the limit' );
	}

	battery( 'upload stage: a wholly refused handover still holds in place' );
	{
		const u = mountUpload( [], null, true );
		await u.api.addRemoteUrls( [ 'not a url' ] );
		await u.api.startStash();
		eq( u.continued(), 0, 'nothing to continue with, so no silent walk to Finish' );
		eq( u.api.reviewing, true, 'the refusal stays on screen' );
	}

	/* ============ cull stage: the stashed extension reaches the record ===== */
	// A candidate's display name is the SOURCE'S TITLE and rarely carries an
	// extension, so the ext the bytes were stashed under is the only thing that
	// knows a fetched photo is a .png. Losing it between Cull and the record
	// published every one of them as .jpg.
	battery( 'cull stage: a kept photo carries the extension it was stashed as' );
	{
		const CullStage = loadVue( 'image-wizard-cull-stage.vue' );
		const stashedFn = apiStub.stashFile;
		apiStub._remote[ 'https://commons.example/logo' ] = {
			kind: 'item',
			blob: new Blob( [ 'bytes' ], { type: 'image/png' } ),
			metadata: { suggestedFileName: 'Nemesis logo.png', title: 'Nemesis logo', source: 'Wikimedia Commons' },
		};
		apiStub.stashFile = () => Promise.resolve( { filekey: 'k9', duplicates: null, duplicateArchive: null } );
		try {
			const confirmed = [];
			const props = vue.reactive( {
				candidates: [ { url: 'https://commons.example/logo', title: 'Nemesis logo' } ],
				remaining: apiStub.MAX_QUEUE,
			} );
			const c = unwrap( CullStage.setup( props, {
				emit: ( e, payload ) => { if ( e === 'confirm' ) { confirmed.push( payload ); } },
			} ) );
			c.toggle( 0 );
			c.startStash();
			await tick(); await tick(); await tick();
			eq( c.results[ 0 ].stashExt, 'png', 'the row records what it stashed' );

			c.finish();
			eq( confirmed[ 0 ][ 0 ].stashExt, 'png', 'and hands it on at confirm' );
			eq( /\./.test( confirmed[ 0 ][ 0 ].name ), false,
				'while the display name has no extension at all — which is the whole problem' );

			// …and main puts it on the record api.extForPhoto reads at publish.
			const MainForCull = loadVue( 'image-wizard-main.vue' );
			const m = unwrap( MainForCull.setup(
				vue.reactive( { mode: 'full', initialFiles: [], initialUrls: [], presetSubject: null, locations: null, subjectLabel: '' } ),
				{ emit: () => {} }
			) );
			m.confirmCull( confirmed[ 0 ] );
			eq( m.files[ 0 ].stashExt, 'png', 'the queued record carries it through to publish' );
		} finally {
			apiStub.stashFile = stashedFn;
		}
	}

	/* =============================== main: the in-place entry stamp ======== */
	// The change tag is read off the RECORD at publish (api.uploadTags), long
	// after the wizard instance that knew its own mode is gone — so what actually
	// has to hold is that Main stamps every record it builds.
	const Main = loadVue( 'image-wizard-main.vue' );

	function mountMain( mode ) {
		const props = vue.reactive( {
			mode: mode, initialFiles: [], initialUrls: [], presetSubject: null, locations: null, subjectLabel: '',
		} );
		return unwrap( Main.setup( props, { emit: () => {} } ) );
	}

	battery( 'main: the Source answer reaches the subject' );
	{
		const m = mountMain( 'full' );
		m.addFiles( [ { id: 'f1', name: 'logo.png', filekey: 'k1', kind: 'file' } ] );
		m.applySource( [ { id: 'f1', source: { kind: 'logo', cards: [ '{{Copyright logo}}' ] } } ] );
		eq( m.files[ 0 ].subject, { logo: true }, 'a logo is flagged for Subject to ask about' );
		m.applySource( [ { id: 'f1', source: { kind: 'mine', cards: [] } } ] );
		eq( m.files[ 0 ].subject, undefined, 'changing the answer drops a subject chosen under it' );
	}
	{
		const props = vue.reactive( {
			mode: 'inplace', initialFiles: [], initialUrls: [], locations: null, subjectLabel: 'Montu',
			presetSubject: { types: [ 'coaster' ], type: 'coaster', rides: [ { page: 'Montu', name: 'Montu' } ] },
		} );
		const m = unwrap( Main.setup( props, { emit: () => {} } ) );
		m.addFiles( [ { id: 'f1', name: 'logo.png', filekey: 'k1', kind: 'file' } ] );
		m.applySource( [ { id: 'f1', source: { kind: 'logo', cards: [] } } ] );
		eq( m.files[ 0 ].subject.logo, true, 'in place, a logo dropped on an article…' );
		eq( m.files[ 0 ].subject.rides, [ { page: 'Montu', name: 'Montu' } ], '…is the logo of that article' );
	}

	/* ============ category picker: a chip added mid-check still gets asked === */
	// The serialising guard used to DISCARD names that arrived while a check was
	// running, so a typo'd category added at the wrong moment silently kept
	// reading as existing — the one signal this picker is here to give.
	battery( 'category picker: a chip added during a check is deferred, not dropped' );
	{
		const CategoryPicker = loadVue( 'image-wizard-category-picker.vue' );
		const asked = [];
		let release;
		const gate = new Promise( ( r ) => { release = r; } );
		const realExist = apiStub.categoriesExist;
		apiStub.categoriesExist = ( names ) => {
			asked.push( names.slice() );
			const answer = {};
			names.forEach( ( n ) => { answer[ n ] = n !== 'Typpo'; } );
			// The first call hangs until released; later ones resolve at once.
			return asked.length === 1 ? gate.then( () => answer ) : Promise.resolve( answer );
		};
		try {
			const props = vue.reactive( { categories: [ 'Alton Towers' ] } );
			const c = unwrap( CategoryPicker.setup( props, { emit: () => {} } ) );
			await tick();
			eq( asked[ 0 ], [ 'Alton Towers' ], 'the seeded chip is asked about' );

			// A second chip lands while the first call is still in flight.
			c.chips = [ { value: 'Alton Towers', label: 'Alton Towers' }, { value: 'Typpo', label: 'Typpo' } ];
			await tick();
			eq( asked.length, 1, 'it is not asked about yet — one query at a time' );

			release();
			await tick(); await tick(); await tick();
			eq( asked[ 1 ], [ 'Typpo' ], 'but it IS asked about once the first settles' );
			eq( c.newNames, [ 'Typpo' ], 'so the chip that has no page is named as new' );
		} finally {
			apiStub.categoriesExist = realExist;
		}
	}
	{
		// The termination guard: a name the API cannot answer for must not be
		// re-queued forever. categoriesExist keys on the SANITISED name, so a chip
		// holding a character no title may carry comes back unkeyed.
		const CategoryPicker = loadVue( 'image-wizard-category-picker.vue' );
		let calls = 0;
		const realExist = apiStub.categoriesExist;
		apiStub.categoriesExist = () => { calls++; return Promise.resolve( {} ); };
		try {
			const props = vue.reactive( { categories: [ 'Bad|Name' ] } );
			const c = unwrap( CategoryPicker.setup( props, { emit: () => {} } ) );
			for ( let i = 0; i < 12; i++ ) { await tick(); }
			eq( calls, 1, 'an unanswerable name is asked about once, not in a loop' );
			eq( c.newNames, [], 'and is left unflagged rather than accused' );
		} finally {
			apiStub.categoriesExist = realExist;
		}
	}

	battery( 'main: in-place stamps its records, the full wizard does not' );
	{
		const m = mountMain( 'inplace' );
		m.addFiles( [ { id: 'f1', name: 'DSC_0001.jpg', filekey: 'k1' } ] );
		eq( m.files.length, 1, 'the record queues' );
		eq( m.files[ 0 ].inplace, true, 'and is stamped in place' );
		// The Cull path can't be reached in place today (Upload renders no URL
		// input when embedded), but it builds records too — so it stamps as well,
		// and this is what catches it if that ever changes.
		m.confirmCull( [ { name: 'a.jpg', filekey: 'k2' } ] );
		eq( m.files[ 1 ].inplace, true, 'a Cull commit would carry the stamp too' );
	}
	{
		const m = mountMain( 'full' );
		m.addFiles( [ { id: 'f1', name: 'DSC_0001.jpg', filekey: 'k1' } ] );
		m.confirmCull( [ { name: 'a.jpg', filekey: 'k2' } ] );
		eq( m.files[ 0 ].inplace, undefined, 'a full-wizard pick carries no stamp…' );
		eq( m.files[ 1 ].inplace, undefined, '…nor does its album commit' );
	}
	{
		// The stamp must not displace what the record is actually for.
		const m = mountMain( 'inplace' );
		m.addFiles( [ { id: 'f1', name: 'DSC_0001.jpg', filekey: 'k1', kind: 'file' } ] );
		eq( m.files[ 0 ].id, 'f1', 'the id survives the merge' );
		eq( m.files[ 0 ].filekey, 'k1', 'so does the filekey' );
		eq( m.files[ 0 ].kind, 'file', 'and the transport marker' );
	}

	battery( 'main: Back onto Cull keeps the tags on the photos still kept' );
	{
		// 53 album photos tagged, Back to Cull to drop the bad ones, Continue —
		// and every tag was gone, because re-confirming built fresh records.
		const m = mountMain( 'full' );
		m.addAlbum( { url: 'https://flickr.example/album', candidates: [] } );
		const kept = [ 'p1', 'p2', 'p3' ].map( ( n ) => (
			{ name: n, filekey: 'k-' + n, sourceUrl: 'https://flickr.example/' + n } ) );
		m.push( 'cull' );
		m.confirmCull( kept );
		const ids = m.files.map( ( f ) => f.id );
		const subject = { types: [ 'coaster' ], rides: [ { page: 'Nemesis', name: 'Nemesis' } ] };
		m.applySubject( m.files.map( ( f ) => ( { id: f.id, subject: subject } ) ) );
		m.applyDetails( [ { id: ids[ 0 ], details: { description: 'Lift hill' } } ] );
		m.applyAllocations( { [ ids[ 0 ] ]: { title: 'Nemesis 1' } } );

		m.goBack();
		eq( m.stage, 'cull', 'Back lands on Cull' );
		eq( m.files.length, 0, 'with the album photos un-committed, as before' );

		m.confirmCull( [ kept[ 0 ], kept[ 2 ] ] );   // p2 dropped
		eq( m.files.map( ( f ) => f.id ), [ ids[ 0 ], ids[ 2 ] ], 'the photos still kept get their ids back' );
		eq( m.files[ 0 ].subject, subject, 'and their subject' );
		eq( m.files[ 1 ].subject, subject, 'every one of them' );
		eq( m.files[ 0 ].details, { description: 'Lift hill' }, 'and their details' );
		eq( m.files[ 0 ].allocation, undefined, 'but not a title resolved against the old batch' );
		eq( m.files[ 0 ].fromAlbum, true, 'and they still un-commit on the next Back' );

		m.goBack();
		m.confirmCull( kept );   // p2 picked again
		eq( m.files[ 1 ].subject, subject, 'a photo dropped and picked again comes back tagged' );

		m.removeAlbum();
		m.addAlbum( { url: 'https://flickr.example/album', candidates: [] } );
		m.confirmCull( [ kept[ 0 ] ] );
		eq( m.files[ m.files.length - 1 ].subject, undefined, 'a new album starts untagged' );
	}

	battery( 'main + cull: a photo removed after Cull stays removed' );
	{
		const m = mountMain( 'full' );
		m.addAlbum( { url: 'https://flickr.example/album', candidates: [] } );
		const kept = [ 'p1', 'p2', 'p3' ].map( ( n ) => (
			{ name: n, filekey: 'k-' + n, sourceUrl: 'https://flickr.example/' + n } ) );
		m.push( 'cull' );
		m.confirmCull( kept );
		const subject = { types: [ 'park' ], park: { page: 'Alton Towers' } };
		m.applySubject( m.files.map( ( f ) => ( { id: f.id, subject: subject } ) ) );
		const p2 = m.files[ 1 ].id;

		m.removeFiles( [ p2 ] );
		eq( m.files.map( ( f ) => f.sourceUrl ), [ kept[ 0 ].sourceUrl, kept[ 2 ].sourceUrl ], 'the photo leaves the batch' );
		eq( m.droppedUrls, [ kept[ 1 ].sourceUrl ], 'and Cull is told, by source URL' );

		m.confirmCull( [ kept[ 1 ] ] );   // picked again on Cull
		eq( m.droppedUrls, [], 'picking it again un-drops it' );
		eq( m.files[ m.files.length - 1 ].subject, subject, 'and it comes back with its tags' );

		m.removeFiles( [ m.files[ 0 ].id ] );
		m.removeAlbum();
		eq( m.droppedUrls, [], 'removing the album forgets the drops' );
	}
	{
		const m = mountMain( 'full' );
		m.addFiles( [ { id: 'f1', name: 'a.jpg', filekey: 'k1', kind: 'file' }, { id: 'f2', name: 'b.jpg', filekey: 'k2', kind: 'file' } ] );
		m.removeFiles( [ 'f1' ] );
		eq( m.files.map( ( f ) => f.id ), [ 'f2' ], 'a local photo is removed the same way' );
		eq( m.droppedUrls, [], 'with nothing for Cull to hear about' );
	}
	{
		const CullStage = loadVue( 'image-wizard-cull-stage.vue' );
		const stashedFn = apiStub.stashFile;
		const urls = [ 'https://commons.example/a', 'https://commons.example/b' ];
		urls.forEach( ( u ) => {
			apiStub._remote[ u ] = {
				kind: 'item', blob: new Blob( [ 'bytes' ], { type: 'image/jpeg' } ),
				metadata: { suggestedFileName: 'x.jpg', title: 'x', source: 'Wikimedia Commons' },
			};
		} );
		let n = 0;
		apiStub.stashFile = () => Promise.resolve( { filekey: 'k' + ( ++n ), duplicates: null, duplicateArchive: null } );
		try {
			const confirmed = [];
			const props = vue.reactive( {
				candidates: urls.map( ( u ) => ( { url: u, title: u } ) ),
				remaining: apiStub.MAX_QUEUE, dropped: [],
			} );
			const c = unwrap( CullStage.setup( props, {
				emit: ( e, payload ) => { if ( e === 'confirm' ) { confirmed.push( payload ); } },
			} ) );
			c.selectAll();
			c.startStash();
			for ( let i = 0; i < 6; i++ ) { await tick(); }
			eq( c.keptCount, 2, 'both stashed' );

			props.dropped = [ urls[ 1 ] ];
			await tick();
			eq( c.selected.has( 1 ), false, 'a dropped photo is deselected on the grid' );
			eq( c.keptCount, 1, 'and leaves the kept rows' );
			c.finish();
			eq( confirmed[ 0 ].map( ( k ) => k.sourceUrl ), [ urls[ 0 ] ], 'so Continue does not add it back' );
		} finally {
			apiStub.stashFile = stashedFn;
		}
	}

	battery( 'subject stage: removing the selected photos' );
	{
		const props = vue.reactive( { files: [ { id: 'a' }, { id: 'b' }, { id: 'c' } ], gallery: true } );
		const removed = [];
		const s = unwrap( SubjectStage.setup( props, { emit: ( e, p ) => { if ( e === 'remove' ) { removed.push( p ); } } } ) );
		eq( s.canRemove, false, 'nothing selected, nothing to remove' );
		s.toggleSelect( 'a' );
		s.toggleSelect( 'c' );
		eq( s.canRemove, true, 'a selection can be removed' );
		s.removeSelected();
		eq( removed, [ [ 'a', 'c' ] ], 'it asks main to remove exactly the selection' );
		eq( s.selectedIds, [], 'and clears it, so the cascade is not left tagging photos that have gone' );
		[ 'a', 'b', 'c' ].forEach( ( id ) => s.toggleSelect( id ) );
		eq( s.canRemove, false, 'never the whole batch' );
		props.gallery = false;
		s.toggleSelect( 'a' );
		eq( s.canRemove, false, 'and never in the file-page editor, which has no gallery' );
	}

	battery( 'main: Back never lands on the in-place preparing screen' );
	{
		// A handed-over link carries its own source, so an in-place run goes
		// straight from the hidden Upload stage to Details. Back from there would
		// mount Upload again.
		const m = mountMain( 'inplace' );
		m.push( 'details' );
		eq( m.showBack, false, 'no Back on the first visible stage of a handover' );
		m.revealSubject();
		eq( m.showBack, true, 'but Back out of Subject, which came after it, is fine' );
	}
	{
		const m = mountMain( 'inplace' );
		m.push( 'source' );
		eq( m.showBack, false, 'a dropped file\'s first stage is Source, still without Back' );
		m.push( 'details' );
		eq( m.showBack, true, 'and Details after it keeps its Back' );
	}
	{
		const m = mountMain( 'full' );
		m.push( 'details' );
		eq( m.showBack, true, 'the full wizard always has Upload to go back to' );
	}
	{
		// Upload mounts again on every Back onto it; main hands the links over once.
		const props = vue.reactive( {
			mode: 'full', initialFiles: [], initialUrls: [ FLICKR ], presetSubject: null, locations: null, subjectLabel: '',
		} );
		const m = unwrap( Main.setup( props, { emit: () => {} } ) );
		eq( m.handoverUrls, [ FLICKR ], 'the handed-over links wait for Upload' );
		m.handoverUrls = [];   // what @incoming-taken does
		eq( props.initialUrls, [ FLICKR ], 'taking them clears main\'s copy, not the prop' );
	}

	battery( 'details stage: the auto category is a chip you can delete' );
	{
		function mountDetails( files ) {
			const Details = loadVue( 'image-wizard-details-stage.vue' );
			const patches = [];
			const api = unwrap( Details.setup(
				{ files, subjectLabel: '', locations: null },
				{ emit: ( name, payload ) => { if ( name === 'apply-subject' ) { patches.push( payload ); } } }
			) );
			return { api, patches, latest: () => patches[ patches.length - 1 ][ 0 ].subject };
		}
		// onMounted doesn't fire on a bare setup() call, so the sync is driven
		// through the watcher by handing it the files it would have seen.
		const ALTON = { page: 'Alton Towers', name: 'Alton Towers' };
		const parked = { types: [ 'coaster' ], park: ALTON, rides: [ { page: 'Nemesis (Alton Towers)' } ], categories: [] };

		const d = mountDetails( [ { id: 1, subject: parked, details: {} } ] );
		d.api.syncAutoCategories();
		eq( d.latest().categories, [ 'Alton Towers' ], 'the park category is materialised so the picker can show it' );
		eq( d.latest().categoriesAuto, [ 'Alton Towers' ], 'and recorded as auto' );

		// Removing it must stick across an unrelated edit.
		const removed = Object.assign( {}, d.latest(), { categories: [] } );
		const d2 = mountDetails( [ { id: 1, subject: removed, details: {} } ] );
		d2.api.syncAutoCategories();
		eq( d2.patches.length, 0, 'a deleted auto category is not quietly put back' );

		// But correcting the park swaps it rather than accumulating both.
		const moved = Object.assign( {}, d.latest(), { park: { page: 'Thorpe Park', name: 'Thorpe Park' } } );
		const d3 = mountDetails( [ { id: 1, subject: moved, details: {} } ] );
		d3.api.syncAutoCategories();
		eq( d3.latest().categories, [ 'Thorpe Park' ], 'the old park category goes, the new one arrives' );

		// A category the user typed themselves is never touched by any of it.
		const manual = Object.assign( {}, d.latest(), { categories: [ 'Alton Towers', 'Night photography' ] } );
		const d4 = mountDetails( [ { id: 1, subject: Object.assign( {}, manual, { park: { page: 'Thorpe Park', name: 'Thorpe Park' } } ), details: {} } ] );
		d4.api.syncAutoCategories();
		eq( d4.latest().categories, [ 'Night photography', 'Thorpe Park' ], 'a hand-picked category survives a park change' );
	}

	battery( 'details stage: an untouched row still publishes what it shows' );
	{
		// The bug this pins down: the rows pre-fill date/coordinates/heading from
		// EXIF, but only a keystroke used to push a draft onto the photo. A
		// contributor who read the row and pressed Publish — the common case,
		// since the pre-fill is usually right — published a file page with no date
		// and no heading, while the coordinates on the same row survived via a
		// fallback of their own further down.
		const EXIF = { date: '2024-08-03', heading: 315.96, gps: { lat: 51.28574, lon: -3.00984 } };
		const SUBJECT = {
			types: [ 'ride' ], park: { page: 'Brean Theme Park' },
			rides: [ { page: 'Lighthouse Boats (Brean Theme Park)' } ]
		};

		function mountForPublish( files ) {
			const Details = loadVue( 'image-wizard-details-stage.vue' );
			const applied = [];
			const d = unwrap( Details.setup(
				{ files, subjectLabel: '', locations: null },
				{ emit: ( name, payload ) => { if ( name === 'apply' ) { applied.push( payload ); } } }
			) );
			return { d, applied };
		}

		const wasResolve = apiStub.resolveBatch;
		apiStub.resolveBatch = () => Promise.resolve( { conflicts: [], allocations: {} } );

		{
			const m = mountForPublish( [ { id: 'p1', subject: SUBJECT, exif: EXIF } ] );
			eq( m.d.val( 'p1', 'date' ), '2024-08-03', 'the row shows the EXIF date' );
			eq( m.d.val( 'p1', 'heading' ), '315.96', 'and the EXIF heading' );
			// Nobody types anything; straight to Publish.
			m.d.publish();
			await tick();
			// The regression is "nothing was applied at all", so check that before
			// reading into the payload — otherwise the failure is a TypeError
			// rather than a sentence saying what went wrong.
			eq( m.applied.length > 0, true, 'publishing commits the rows' );
			const details = ( ( m.applied[ 0 ] || [] )[ 0 ] || {} ).details || {};
			eq( details.date, '2024-08-03', 'the date the row showed reaches the photo' );
			eq( details.heading, '315.96', 'so does the heading' );
			eq( details.lat, '51.28574', 'and the position it was showing all along' );
			eq( details.lon, '-3.00984', 'both halves of it' );
		}
		{
			// A cleared field commits as empty rather than reverting to EXIF — the
			// row said "no date", and that is what has to travel.
			const m = mountForPublish( [ { id: 'p1', subject: SUBJECT, exif: EXIF } ] );
			m.d.onEdit( 'p1', 'date', '' );
			m.d.publish();
			await tick();
			const last = m.applied[ m.applied.length - 1 ][ 0 ].details;
			eq( last.date, null, 'an emptied date commits as empty' );
		}
		{
			// Every photo in the batch, not just one that happened to be edited.
			const m = mountForPublish( [
				{ id: 'p1', subject: SUBJECT, exif: EXIF },
				{ id: 'p2', subject: SUBJECT, exif: EXIF }
			] );
			m.d.publish();
			await tick();
			eq( m.applied[ 0 ].map( ( u ) => u.id ), [ 'p1', 'p2' ], 'both rows commit' );
			eq( m.applied[ 0 ][ 1 ].details.date, '2024-08-03', 'the second row keeps its date too' );
		}

		apiStub.resolveBatch = wasResolve;
	}

	battery( 'source stage: the bulk actions say what they act on' );
	{
		// The heading over the per-photo fields and the shortcut beside it are
		// the same claim twice, and what a row asks for depends on the source:
		// Pexels wants a link, Flickr wants a link and an author, Other wants a
		// licence template as well. A fixed "details" would be a lie about a
		// section holding one field.
		function mountSource( sourceId, foundMode ) {
			const Stage = loadVue( 'image-wizard-source-stage.vue' );
			const api = unwrap( Stage.setup(
				{ files: [ { id: 'p1', kind: 'file', name: 'IMG_5274.jpeg' } ] },
				{ emit: () => {} }
			) );
			api.onBatchUpdate( {
				branch: 'found',
				foundMode: foundMode || 'known',
				sourceId: sourceId
			} );
			return api;
		}

		const pexels = mountSource( 'pexels' );
		eq( pexels.batchFields.url, true, 'a link is always asked for' );
		eq( pexels.batchFields.author, false, 'Pexels needs no author' );
		eq( pexels.bulkTitle, 'Link to each original', 'one field, so the heading names it' );
		eq( pexels.bulkCopyLabel, 'Copy the first link to all', 'and so does the shortcut' );

		const flickr = mountSource( 'flickr' );
		eq( flickr.batchFields.author, true, 'Flickr needs an author' );
		eq( flickr.bulkTitle, 'Details for each photo', 'two fields are not "the original link"' );
		eq( flickr.bulkCopyLabel, 'Copy the first photo\u2019s details to all', 'the shortcut follows the heading' );

		const other = mountSource( 'other' );
		eq( other.batchFields.licence, true, 'an unlisted source needs its licence typed' );
		eq( other.bulkTitle, 'Details for each photo', 'three fields, likewise' );

		// "I'm not sure how it's licensed" asks for the link and nothing else,
		// whichever source is selected underneath it.
		const unsure = mountSource( 'flickr', 'unsure-lic' );
		eq( unsure.batchFields.author, false, 'the unsure branch drops the author field' );
		eq( unsure.bulkTitle, 'Link to each original', 'so the heading goes back to the link' );
	}

	battery( 'source stage: a hand-picked Flickr photo takes its licence from its link' );
	{
		const FL = 'https://www.flickr.com/photos/sniegowski/50814179212/';
		const CO = 'https://commons.wikimedia.org/wiki/File:X.jpg';
		const flickrMeta = {
			source: 'Flickr', license: 'cc-by-nc-sa-2.0', author: 'Don Sniegowski', sourceUrl: FL,
			cards: [ '{{Flickr|' + FL + '}}', '{{CC-BY-NC-SA|type=2.0}}' ]
		};
		apiStub._remote[ FL ] = { kind: 'item', blob: null, metadata: flickrMeta };
		apiStub._remote[ CO ] = { kind: 'item', blob: null, metadata: { source: 'Wikimedia Commons', license: 'cc-by-sa-4.0', cards: [] } };

		function mountFound( files ) {
			const Stage = loadVue( 'image-wizard-source-stage.vue' );
			const applied = [];
			const api = unwrap( Stage.setup(
				{ files: files },
				{ emit: ( name, patches ) => { if ( name === 'apply' ) { applied.push( patches ); } } }
			) );
			api.onBatchUpdate( { branch: 'found', foundMode: 'known' } );
			const sourceOf = ( id ) => {
				for ( let i = applied.length - 1; i >= 0; i-- ) {
					const hit = applied[ i ].filter( ( u ) => u.id === id )[ 0 ];
					if ( hit ) { return hit.source; }
				}
				return null;
			};
			return { api, sourceOf };
		}

		// Link first, then the source: choosing the source is a click, so the
		// lookup goes out at once rather than after the typing debounce.
		const s = mountFound( [ { id: 'p1', kind: 'file', name: 'a.jpg' }, { id: 'p2', kind: 'file', name: 'b.jpg' } ] );
		s.api.onPhotoUpdate( 'p1', { url: FL } );
		s.api.onPhotoUpdate( 'p2', { url: FL, author: 'Typed by hand' } );
		s.api.onBatchUpdate( { sourceId: 'flickr' } );
		eq( s.api.lookupNote( 'p1' ), { type: 'pending', text: 'Checking the licence on Flickr…' }, 'says it is checking' );
		eq( s.api.canContinue, false, 'and holds the stage until the answer is in' );
		await tick();
		eq( s.sourceOf( 'p1' ).license, 'cc-by-nc-sa-2.0', 'publishes what Flickr says, not CC BY-SA 4.0' );
		eq( s.sourceOf( 'p1' ).cards, flickrMeta.cards, 'with the backend’s cards' );
		eq( s.api.ps( 'p1' ).author, 'Don Sniegowski', 'an empty credit is filled from Flickr' );
		eq( s.sourceOf( 'p2' ).author, 'Typed by hand', 'a typed credit is left alone' );
		eq( s.api.lookupNote( 'p1' ), { type: 'ok', text: 'On Flickr this photo is CC BY-NC-SA 2.0.' }, 'and shows the licence' );
		eq( s.api.canContinue, true, 'then lets the stage continue' );

		// A Commons link under Flickr, and a link the backend refuses.
		const e = mountFound( [ { id: 'q1', kind: 'file', name: 'a.jpg' }, { id: 'q2', kind: 'file', name: 'b.jpg' } ] );
		e.api.onPhotoUpdate( 'q1', { url: CO, author: 'A' } );
		e.api.onPhotoUpdate( 'q2', { url: 'https://www.flickr.com/photos/someone/404/', author: 'A' } );
		e.api.onBatchUpdate( { sourceId: 'flickr' } );
		await tick();
		eq( e.api.lookupNote( 'q1' ), { type: 'error', text: 'That link isn’t a photo on Flickr.' }, 'a link to another site is refused' );
		eq( e.api.lookupNote( 'q2' ).type, 'error', 'a failed fetch is an error' );
		eq( e.api.lookupNote( 'q2' ).text,
			'no stub for https://www.flickr.com/photos/someone/404/ Check that the link goes to this photo on Flickr.',
			'which says what went wrong and what to check' );
		eq( e.sourceOf( 'q1' ), null, 'neither has a source to publish' );
		eq( e.api.canContinue, false, 'so the stage cannot continue' );

		// Editing the link after a good answer makes that answer stale.
		s.api.onPhotoUpdate( 'p1', { url: 'https://www.flickr.com/photos/someone/1/' } );
		eq( s.api.canContinue, false, 'a changed link has to be read again' );
		eq( s.api.lookupNote( 'p1' ), null, 'and shows nothing while the typing settles' );
	}

	battery( 'source stage: a YouTube still takes its video’s licence, or is refused' );
	{
		const CC = 'https://www.youtube.com/watch?v=5FD5DlFpvhM', CC2 = 'https://www.youtube.com/watch?v=MdpR05rucRE';
		const STANDARD = 'https://www.youtube.com/watch?v=hwKD3Z-ynys', GONE = 'https://www.youtube.com/watch?v=XB58MvLxjWA';
		const SILENT = 'https://www.youtube.com/watch?v=aaaaaaaaaaa', FLICKR = 'https://www.flickr.com/photos/sniegowski/50814179212/';
		const video = ( url, title, author ) => ( { kind: 'item', blob: { size: 0 }, metadata: {
			source: 'YouTube (CC BY)', license: 'cc-by-3.0', title: title, author: author, sourceUrl: url, imageRefused: true,
			cards: [ '{{YouTube image creative commons|' + url.replace( /=/g, '{{=}}' ) + '}}' ] } } );
		const refusals = {
			[ STANDARD ]: 'That video isn\'t under a Creative Commons licence, so we can\'t use images from it.',
			[ GONE ]: 'We can\'t see that video on YouTube, so we can\'t check its licence.',
			[ SILENT ]: ''
		};
		apiStub._remote[ CC ] = video( CC, 'Soaky Mountain', 'Canobie Coaster' );
		apiStub._remote[ CC2 ] = video( CC2, 'Cornwall Coaster', 'Xomos' );
		const realFetch = apiStub.fetchRemote;
		apiStub.fetchRemote = ( url ) => url in refusals ? Promise.reject( new Error( refusals[ url ] ) ) : realFetch( url );

		function mountStills( links ) {
			const applied = {};
			const api = unwrap( loadVue( 'image-wizard-source-stage.vue' ).setup(
				{ files: Object.keys( links ).map( ( id ) => ( { id: id, kind: 'file', name: id + '.png', filekey: 'OWN' } ) ) },
				{ emit: ( name, patches ) => { if ( name === 'apply' ) { patches.forEach( ( u ) => { applied[ u.id ] = u.source; } ); } } }
			) );
			Object.keys( links ).forEach( ( id ) => api.onPhotoUpdate( id, { url: links[ id ] } ) );
			api.onBatchUpdate( { branch: 'found', foundMode: 'known', sourceId: 'youtube' } );
			return { api, applied };
		}

		const ok = mountStills( { a: CC } );
		eq( ok.api.lookupNote( 'a' ), { type: 'pending', text: 'Checking the licence on YouTube…' }, 'says it is checking' );
		eq( ok.api.canContinue, false, 'and waits for the answer' );
		await tick();
		eq( ok.api.lookupNote( 'a' ), { type: 'ok', text: '“Soaky Mountain” by Canobie Coaster is CC BY 3.0 on YouTube.' },
			'names the video, so a wrong link shows' );
		eq( [ ok.applied.a.license, ok.applied.a.author, ok.applied.a.cards ], [ 'cc-by-3.0', 'Canobie Coaster', apiStub._remote[ CC ].metadata.cards ],
			'the channel is credited' );
		eq( [ ok.api.canContinue, ok.api.originalNote( 'a' ) ], [ true, null ], 'the still publishes as it is, with no original to swap in' );

		ok.api.onPhotoUpdate( 'a', { url: CC2 } );
		eq( ok.api.canContinue, false, 'a changed link is checked again' );
		await new Promise( ( r ) => setTimeout( r, 600 ) );
		eq( ok.applied.a.author, 'Xomos', 'and the first video’s channel is not left as the credit' );
		ok.api.onPhotoUpdate( 'a', { author: 'Typed by hand' } );
		ok.api.onPhotoUpdate( 'a', { url: CC } );
		await new Promise( ( r ) => setTimeout( r, 600 ) );
		eq( ok.applied.a.author, 'Typed by hand', 'a typed credit still stays' );

		const no = mountStills( { s: STANDARD, g: GONE, q: SILENT, f: FLICKR } );
		await tick();
		eq( no.api.lookupNote( 's' ), { type: 'error', text: refusals[ STANDARD ] }, 'a standard-licence video is refused, in the service’s words alone' );
		eq( no.api.lookupNote( 'g' ), { type: 'error', text: refusals[ GONE ] }, 'so is one we can’t see' );
		eq( no.api.lookupNote( 'q' ).text, 'We couldn’t check that video’s licence on YouTube. Try again later.', 'a failure with no reason still says something' );
		eq( no.api.lookupNote( 'f' ).text, 'That link isn’t to a video on YouTube.', 'a Flickr link is not a video' );
		eq( [ no.applied.s, no.applied.g, no.applied.q, no.applied.f ], [ null, null, null, null ], 'none has a source to publish' );
		eq( no.api.canContinue, false, 'so the stage cannot continue' );
		apiStub.fetchRemote = realFetch;
	}

	battery( 'source stage: a saved preview is swapped for its full-size original' );
	{
		// What ExampleAsh's uploads looked like: the 960 px preview saved off
		// Commons, picked as a file, then "found on Commons" with the link.
		const CO = 'https://commons.wikimedia.org/wiki/File:Nyckelpigan.jpg';
		const CO2 = 'https://commons.wikimedia.org/wiki/File:Other.jpg';
		const meta = { source: 'Wikimedia Commons', license: 'cc-by-sa-4.0', author: 'Holger', sourceUrl: CO,
			cards: [], suggestedFileName: 'Nyckelpigan.png', date: '2018:06:02 10:00:00' };
		const BLOB = { size: 4000000, type: 'image/png', _size: { width: 4000, height: 3000 } };
		apiStub._remote[ CO ] = { kind: 'item', blob: BLOB, metadata: meta };
		apiStub._remote[ CO2 ] = { kind: 'item', blob: { size: 10, type: 'image/jpeg', _size: { width: 4000, height: 3000 } },
			metadata: Object.assign( {}, meta, { sourceUrl: CO2 } ) };

		const was = { size: apiStub.imageSizeOf, stash: apiStub.stashFile, info: apiStub.stashImageInfo };
		let stashes = [];
		let nextStash = { filekey: 'ORIG', duplicates: null };
		// A real tick, as decoding takes in a browser, so "while comparing" is observable.
		apiStub.imageSizeOf = ( blob ) => new Promise( ( r ) => setTimeout( () => r( blob && blob._size || null ), 0 ) );
		apiStub.stashFile = ( blob, ext ) => { stashes.push( ext ); return Promise.resolve( nextStash ); };
		apiStub.stashImageInfo = () => Promise.resolve( null );
		const flush = async () => { for ( let i = 0; i < 12; i++ ) { await tick(); } };

		function mount( own ) {
			const Stage = loadVue( 'image-wizard-source-stage.vue' );
			const props = vue.reactive( { files: [ Object.assign( {
				id: 'p1', kind: 'file', name: 'Nyckelpigan.jpg', filekey: 'OWN', stashExt: undefined,
				size: { width: 960, height: 720 }, exif: { gps: { lat: 59.3, lon: 18.1 }, date: '2019-07-01', heading: 90 }
			}, own || {} ) ] } );
			const apply = ( patches ) => {
				const byId = new Map( patches.map( ( u ) => [ u.id, u ] ) );
				props.files = props.files.map( ( f ) => byId.has( f.id ) ? Object.assign( {}, f, byId.get( f.id ) ) : f );
			};
			const api = unwrap( Stage.setup( props, { emit: ( name, patches ) => {
				if ( name === 'patch-files' ) { apply( patches ); }
				if ( name === 'apply' ) { apply( patches.map( ( u ) => ( { id: u.id, source: u.source } ) ) ); }
			} } ) );
			api.onBatchUpdate( { branch: 'found', foundMode: 'known' } );
			api.onPhotoUpdate( 'p1', { url: CO } );
			api.onBatchUpdate( { sourceId: 'commons' } );
			return { api, file: () => props.files[ 0 ] };
		}

		const s = mount();
		await tick();
		eq( s.api.canContinue, false, 'Continue waits while the sizes are compared' );
		eq( s.api.originalNote( 'p1' ).text, 'Comparing your copy with the photo on Wikimedia Commons\u2026', 'and says why' );
		await flush();
		eq( s.file().filekey, 'ORIG', 'the full-size original is what publishes' );
		eq( s.file().stashExt, 'png', 'under the original’s own extension' );
		eq( stashes, [ 'png' ], 'stashed once' );
		eq( s.file().original.state, 'used', 'and the record says so, for the transport tag' );
		eq( s.file().exif, { gps: { lat: 59.3, lon: 18.1 }, date: '2018-06-02', heading: 90 },
			'the source site’s date wins; what it doesn’t say is kept from the copy' );
		eq( s.api.originalNote( 'p1' ).text,
			'We’ll upload the full-size photo from Wikimedia Commons (4000 × 3000) instead of your copy (960 × 720).',
			'the note says what will be uploaded, with both sizes' );
		eq( s.api.originalNote( 'p1' ).actionLabel, 'Keep my copy', 'with a way out' );
		eq( s.api.canContinue, true, 'then Continue is free' );

		s.api.onOriginalAction( 'p1', 'keep' );
		eq( s.file().filekey, 'OWN', 'keeping the copy puts the uploader’s file back' );
		eq( s.file().stashExt || null, null, 'with its own extension (none: the file name carries it)' );
		eq( s.file().exif.date, '2019-07-01', 'and its own date' );
		eq( s.file().original.state, 'kept', 'and remembers the choice' );
		eq( s.api.originalNote( 'p1' ).text, 'You’re uploading your copy (960 × 720). Wikimedia Commons has it at 4000 × 3000.',
			'the note still offers the original' );
		s.api.onOriginalAction( 'p1', 'use' );
		await flush();
		eq( s.file().filekey, 'ORIG', 'changing their mind uses the original again' );
		eq( stashes.length, 1, 'from the stash already made, not a second upload' );

		s.api.onPhotoUpdate( 'p1', { url: CO2 } );
		eq( s.file().filekey, 'OWN', 'a changed link puts the uploader’s copy back at once' );
		eq( s.file().original, null, 'and forgets the old original' );
		await new Promise( ( r ) => setTimeout( r, 600 ) );
		await flush();
		eq( s.file().original && s.file().original.url, CO2, 'the new link is compared in its turn' );

		s.api.onBatchUpdate( { branch: 'mine' } );
		eq( s.file().filekey, 'OWN', 'and saying it is their own photo undoes the swap too' );

		// Bigger but another shape: maybe cropped, so only offered.
		apiStub._remote[ CO ].blob = { size: 10, type: 'image/png', _size: { width: 4000, height: 2000 } };
		stashes = [];
		const crop = mount();
		await flush();
		eq( crop.file().filekey, 'OWN', 'a different shape is never swapped by itself' );
		eq( stashes, [], 'or uploaded before it is asked for' );
		eq( crop.api.originalNote( 'p1' ).actionLabel, 'Use the full-size photo', 'it is offered instead' );
		crop.api.onOriginalAction( 'p1', 'use' );
		await flush();
		eq( crop.file().filekey, 'ORIG', 'and used when asked' );

		// No real gain: nothing said, nothing done.
		apiStub._remote[ CO ].blob = { size: 10, type: 'image/png', _size: { width: 1000, height: 750 } };
		const same = mount();
		await flush();
		eq( [ same.file().filekey, same.file().original, same.api.originalNote( 'p1' ) ], [ 'OWN', undefined, null ],
			'a copy near enough full size is left alone' );

		// The original is already on the wiki.
		apiStub._remote[ CO ].blob = BLOB;
		nextStash = { filekey: 'DUP', duplicates: [ 'Nyckelpigan_(Gröna_Lund)_01.jpg' ] };
		const dup = mount();
		await flush();
		eq( dup.file().filekey, 'OWN', 'a duplicate original is not swapped in' );
		eq( dup.api.originalNote( 'p1' ).link.title, 'File:Nyckelpigan (Gröna Lund) 01.jpg', 'the note names the file already here' );

		Object.assign( apiStub, { imageSizeOf: was.size, stashFile: was.stash, stashImageInfo: was.info } );
	}

	battery( 'source: the own-work credit' );
	{
		// The picker prefills the account name when "I took this myself" is
		// chosen, so the box shows what is about to be published. It is an
		// answer to edit, not a blank to fill — and editing it has to survive
		// changing the branch and coming back.
		function mountSourcePicker( selection ) {
			const Picker = loadVue( 'image-wizard-source-picker.vue' );
			const patches = [];
			const api = unwrap( Picker.setup(
				{ selection: selection || {}, perItemFields: true, currentUser: 'Alex' },
				{ emit: ( name, p ) => { if ( name === 'update' ) { patches.push( p ); } } }
			) );
			return { api: api, patches: patches };
		}

		const fresh = mountSourcePicker( {} );
		fresh.api.chooseBranch( 'mine' );
		eq( fresh.patches[ 0 ], { branch: 'mine', credit: 'Alex' }, 'choosing own work seeds the account name' );

		const edited = mountSourcePicker( { branch: 'found', credit: 'Robin Example' } );
		edited.api.chooseBranch( 'mine' );
		eq( edited.patches[ 0 ], { branch: 'mine' }, 'a credit already typed is never overwritten' );

		const found = mountSourcePicker( {} );
		found.api.chooseBranch( 'found' );
		eq( found.patches[ 0 ], { branch: 'found' }, 'no credit on a branch that has an author field instead' );

		// End to end through the stage: the credit is a batch answer (one
		// uploader per batch), so it reaches every photo's built source.
		const wasGet = mw.config.get;
		mw.config.get = ( k ) => ( k === 'wgUserName' ? 'Alex' : null );
		try {
			const Stage = loadVue( 'image-wizard-source-stage.vue' );
			const applied = [];
			const api = unwrap( Stage.setup(
				{ files: [ { id: 'p1', kind: 'file', name: 'a.jpg' }, { id: 'p2', kind: 'file', name: 'b.jpg' } ] },
				{ emit: ( name, patches ) => { if ( name === 'apply' ) { applied.push( patches ); } } }
			) );
			api.onBatchUpdate( { branch: 'mine', credit: 'Robin Example' } );
			const last = applied[ applied.length - 1 ];
			eq( last.map( ( u ) => u.source.author ),
				[ '[[User:Alex|Robin Example]]', '[[User:Alex|Robin Example]]' ],
				'both photos credit the typed name, linked to the account' );
			eq( last[ 0 ].source.sel.credit, 'Robin Example', 'and it rides back for a Back into the stage' );
		} finally {
			mw.config.get = wasGet;
		}
	}

	battery( 'file-page editor: what it seeds, and what it writes' );
	{
		// A file page of the shape the backfill leaves behind: description and
		// provenance filled in by hand years ago, no attraction/park/type.
		const PAGE_TEXT = [
			'{{Image documentation',
			'|description=[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
			'|source=own',
			'|license=CC-BY-SA',
			'}}',
			'[[Category:Alton Towers]]'
		].join( '\n' );
		const fetched = {
			title: 'File:Nemesis 2013 01.jpg', text: PAGE_TEXT,
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		};

		let saved = null, moved = null;
		apiStub.fetchFilePage = () => Promise.resolve( fetched );
		apiStub.checkUploadAccess = () => Promise.resolve( {
			ok: true, loggedIn: true, name: 'Alex', missing: [], block: null,
			rights: [ 'edit', 'upload', 'movefile' ]
		} );
		apiStub.suggestTitle = ( photo ) => {
			apiStub._suggestedFor = photo;
			return Promise.resolve( 'Nemesis (Alton Towers) 2013 01' );
		};
		apiStub.categoriesExist = () => Promise.resolve( {} );
		apiStub.fileGeo = () => Promise.resolve( { gps: { lat: 52.9878, lon: -1.8916 }, date: '2013-06-01', heading: null } );
		apiStub.saveFilePage = ( page, text, summary ) => {
			saved = { page, text, summary };
			return Promise.resolve( {} );
		};
		apiStub.moveFile = ( from, to ) => { moved = { from, to }; return Promise.resolve( {} ); };
		// save() navigates on success; nothing to navigate to in node.
		global.location = { href: '' };

		const Editor = loadVue( 'image-doc-editor.vue' );
		const e = unwrap( Editor.setup( {}, { emit: () => {} } ) );
		e.open( { title: 'File:Nemesis 2013 01.jpg' } );
		await tick();
		await tick();

		eq( e.fatal, '', 'a page with a documentation template opens cleanly' );
		eq( e.description, '[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]', 'the description seeds from the template' );
		eq( e.categories, [ 'Alton Towers' ], 'the categories seed from the page, not from the template' );
		eq( e.titleStem, 'Nemesis 2013 01', 'the title seeds without its File: prefix or extension' );
		eq( e.extension, 'jpg', 'which is kept aside to re-append on a rename' );
		eq( e.canMove, true, 'the rename field is offered to someone holding movefile' );
		// The photo's own coordinates reach the cascade, so the park picker offers
		// nearby parks here exactly as it does on a fresh upload.
		eq( e.stageFiles[ 0 ].exif.gps, { lat: 52.9878, lon: -1.8916 },
			'the file\'s EXIF position is handed to the subject stage' );
		eq( ( apiStub._suggestedFor.details || {} ).date, '2013-06-01',
			'and its date feeds the suggested title\'s year' );

		// Tag it the way the subject stage would, then save.
		e.onSubject( [ { id: 'doc', subject: {
			types: [ 'coaster' ], type: 'coaster',
			park: { page: 'Alton Towers', name: 'Alton Towers' },
			rides: [ { page: 'Nemesis (Alton Towers)', name: 'Nemesis' } ],
			categories: [ 'Alton Towers' ]
		} } ] );
		e.subjectComplete = true;
		e.save();
		await tick();
		await tick();

		eq( saved.text, [
			'{{Image documentation',
			'|description=[[Nemesis (Alton Towers)|Nemesis]] at [[Alton Towers]]',
			'|attraction=Nemesis (Alton Towers)',
			'|park=Alton Towers',
			'|type=Roller coaster',
			'|source=own',
			'|license=CC-BY-SA',
			'}}',
			'[[Category:Alton Towers]]'
		].join( '\n' ), 'the three subject params are written and nothing else moves' );
		eq( saved.page.baseTimestamp, 'T1', 'pinned to the revision the dialog was seeded from' );
		eq( moved, null, 'an untouched title is not a rename' );
	}
	battery( 'file-page editor: an edited description cannot break out of the param' );
	{
		const PAGE_TEXT = '{{Image documentation\n|description=Nemesis\n|source=own\n}}';
		let saved = null;
		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:Nemesis 2013 01.jpg', text: PAGE_TEXT,
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		apiStub.saveFilePage = ( page, text ) => { saved = text; return Promise.resolve( {} ); };
		apiStub.moveFile = () => Promise.resolve( {} );

		const Editor = loadVue( 'image-doc-editor.vue' );
		const e = unwrap( Editor.setup( {}, { emit: () => {} } ) );
		e.open( { title: 'File:Nemesis 2013 01.jpg' } );
		await tick();
		await tick();

		e.description = 'Nemesis | the queue line, and a }} for luck';
		e.subjectComplete = true;
		e.save();
		await tick();
		await tick();

		eq( /\|description=Nemesis &#124; the queue line, and a &#125;&#125; for luck\n/.test( saved ), true,
			'the pipe and the closer are escaped on the way in' );
		eq( ( saved.match( /\}\}/g ) || [] ).length, 1,
			'so the template still has exactly one closer — its own' );
		eq( wtCodec.readParams( saved ).source, 'own',
			'and the params after the description are still readable' );
	}
	{
		// …but a description nobody touched goes back byte-identical. Escaping an
		// untouched value would rewrite pages this editor was asked to leave alone.
		const PAGE_TEXT = '{{Image documentation\n|description=A {{tpl}} and a | pipe\n|source=own\n}}';
		let saved = null;
		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:X.jpg', text: PAGE_TEXT,
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		apiStub.saveFilePage = ( page, text ) => { saved = text; return Promise.resolve( {} ); };

		const Editor = loadVue( 'image-doc-editor.vue' );
		const e = unwrap( Editor.setup( {}, { emit: () => {} } ) );
		e.open( { title: 'File:X.jpg' } );
		await tick();
		await tick();
		e.subjectComplete = true;
		e.save();
		await tick();
		await tick();
		eq( saved, null, 'nothing changed, so nothing was written at all' );
	}
	{
		// The suggestion is offered, never applied: a save with the title left
		// alone must not quietly rename the file to the wizard's own naming.
		let moved = null;
		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:Old name.jpg', text: '{{Image documentation\n|park=Alton Towers\n|type=Park\n}}',
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		apiStub.saveFilePage = () => Promise.resolve( {} );
		apiStub.moveFile = ( from, to ) => { moved = { from, to }; return Promise.resolve( {} ); };

		const Editor = loadVue( 'image-doc-editor.vue' );
		const e = unwrap( Editor.setup( {}, { emit: () => {} } ) );
		e.open( { title: 'File:Old name.jpg' } );
		await tick();
		await tick();
		eq( e.titleSuggestion, 'Nemesis (Alton Towers) 2013 01', 'a suggestion is offered' );

		e.subjectComplete = true;
		e.save();
		await tick();
		await tick();
		eq( moved, null, 'and ignoring it renames nothing' );

		// Accepting it does rename — and re-appends the extension.
		e.open( { title: 'File:Old name.jpg' } );
		await tick();
		await tick();
		e.titleStem = 'Nemesis (Alton Towers) 2013 01';
		e.subjectComplete = true;
		e.save();
		await tick();
		await tick();
		eq( moved, { from: 'File:Old name.jpg', to: 'File:Nemesis (Alton Towers) 2013 01.jpg' },
			'accepting it moves the file, extension restored' );
	}
	{
		// Coordinates typed onto the page beat whatever the camera guessed —
		// someone put them there, and on a scanned or corrected photo the EXIF
		// may be plain wrong.
		const PARAMS = '\n|latitude=52.9878\n|longitude=-1.8916\n|park=Alton Towers\n|type=Park\n}}';
		let asked = false;
		// EXIF that disagrees with the page, so which one wins is visible.
		apiStub.fileGeo = () => {
			asked = true;
			return Promise.resolve( { gps: { lat: 0, lon: 0 }, date: '1999-01-01', heading: null } );
		};

		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:Nemesis.jpg', text: '{{Image documentation|date=2013-06-01' + PARAMS,
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		const Editor = loadVue( 'image-doc-editor.vue' );
		const e = unwrap( Editor.setup( {}, { emit: () => {} } ) );
		e.open( { title: 'File:Nemesis.jpg' } );
		await tick();
		await tick();
		eq( e.stageFiles[ 0 ].exif.gps, { lat: 52.9878, lon: -1.8916 }, 'the page\'s own coordinates are used' );
		eq( asked, false, 'and with a date on the page too, the file\'s EXIF is not fetched at all' );

		// Coordinates on the page but no date: the EXIF read still happens, for
		// the year the suggested title needs — and must not overwrite the
		// coordinates someone typed.
		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:Nemesis.jpg', text: '{{Image documentation' + PARAMS,
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		const e2 = unwrap( loadVue( 'image-doc-editor.vue' ).setup( {}, { emit: () => {} } ) );
		e2.open( { title: 'File:Nemesis.jpg' } );
		await tick();
		await tick();
		eq( asked, true, 'the EXIF is read for the missing date' );
		eq( e2.stageFiles[ 0 ].exif.gps, { lat: 52.9878, lon: -1.8916 },
			'but the page\'s coordinates survive it — someone typed those' );

		// The real-world shape: no coordinate params on the doc template at all,
		// a {{Location}} sitting next to it. This is what File:Sky Coaster,
		// Wet'n'Wild (2026).jpg looks like, and reading only the doc template's
		// params left its park suggestions empty.
		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:Sky Coaster.jpg',
			text: '{{Information\n|description=Sky Coaster\n|date=2026-02-03\n}}\n{{Location|-27.91367|153.31831}}',
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		const e3 = unwrap( loadVue( 'image-doc-editor.vue' ).setup( {}, { emit: () => {} } ) );
		e3.open( { title: 'File:Sky Coaster.jpg' } );
		await tick();
		await tick();
		eq( e3.stageFiles[ 0 ].exif.gps, { lat: -27.91367, lon: 153.31831 },
			'a {{Location}} beside the doc template reaches the cascade' );
	}
	{
		// The {{en|1=…}} wrapper MediaWiki's own UploadWizard left on thousands of
		// imported files: hidden in the field, preserved in the wikitext.
		const WRAPPED = [
			'{{Information',
			'|description={{en|1=Sky Coaster at Wet\'n\'Wild Gold Coast in 2026}}',
			'|date=2026-02-03',
			'}}'
		].join( '\n' );
		let saved = null;
		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:Sky Coaster.jpg', text: WRAPPED,
			revid: 7, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		apiStub.saveFilePage = ( page, text ) => { saved = text; return Promise.resolve( {} ); };
		apiStub.fileGeo = () => Promise.resolve( { gps: null, date: null, heading: null } );

		const Editor = loadVue( 'image-doc-editor.vue' );
		const e = unwrap( Editor.setup( {}, { emit: () => {} } ) );
		e.open( { title: 'File:Sky Coaster.jpg' } );
		await tick();
		await tick();
		eq( e.description, 'Sky Coaster at Wet\'n\'Wild Gold Coast in 2026',
			'the field shows the sentence, not the markup around it' );
		eq( e.wrapper.lang, 'en', 'and the wrapper is remembered so the hint can name it' );

		// Saving without touching the description leaves it byte-identical.
		e.subjectComplete = true;
		e.onSubject( [ { id: 'doc', subject: {
			types: [ 'park' ], type: 'park', park: { page: 'Wet\'n\'Wild Gold Coast' }, categories: []
		} } ] );
		e.save();
		await tick();
		await tick();
		eq( /\|description=\{\{en\|1=Sky Coaster at Wet'n'Wild Gold Coast in 2026\}\}/.test( saved ), true,
			'an untouched description is written back exactly as it was found' );

		// Editing it puts the new sentence back inside the same wrapper.
		e.open( { title: 'File:Sky Coaster.jpg' } );
		await tick();
		await tick();
		e.description = 'Sky Coaster at night';
		e.subjectComplete = true;
		e.save();
		await tick();
		await tick();
		eq( /\|description=\{\{en\|1=Sky Coaster at night\}\}/.test( saved ), true,
			'an edited one is re-wrapped — hiding the markup never deletes it' );
	}
	{
		// A page the editor cannot safely touch says so and hands back the plain
		// edit link, rather than opening an editor that would write nothing.
		apiStub.fetchFilePage = () => Promise.resolve( {
			title: 'File:Bare.jpg', text: '{{copyright logo}}\n[[Category:Logos]]',
			revid: 1, baseTimestamp: 'T1', startTimestamp: 'T2', missing: false
		} );
		const Editor = loadVue( 'image-doc-editor.vue' );
		const e = unwrap( Editor.setup( {}, { emit: () => {} } ) );
		e.open( { title: 'File:Bare.jpg' } );
		await tick();
		await tick();
		eq( /no \{\{Image documentation\}\} template/.test( e.fatal ), true,
			'a page without the template is refused' );
	}

	battery( 'location: a nominated former stint is on the photos before Details mounts' );
	{
		// The bug: Details pushed the nominated stint on mount, then its own
		// mount-time category sync wrote the stale subject (today's park) back.
		const KI = { page: 'Kings Island', name: 'Kings Island' };
		const GL = { page: 'Geauga Lake & Wildwater Kingdom', name: 'Geauga Lake & Wildwater Kingdom' };
		const preset = { types: [ 'coaster' ], park: KI, rides: [ { page: 'Firehawk', name: 'Firehawk' } ] };
		const locations = [
			{ present: true, park: KI, rideName: 'Firehawk' },
			{ present: false, park: GL, era: '2001–2006', rideName: 'X-Flight', isDefault: true }
		];
		const props = vue.reactive( {
			mode: 'inplace', initialFiles: [], initialUrls: [], presetSubject: preset, locations, subjectLabel: 'Firehawk',
		} );
		const m = unwrap( Main.setup( props, { emit: () => {} } ) );
		m.addFiles( [ { id: 'x1' } ] );
		eq( m.files[ 0 ].subject.park.page, GL.page, 'the nominated park is stamped with the subject' );
		eq( m.files[ 0 ].subject.rides[ 0 ].name, 'X-Flight', 'with the name the ride bore there' );
		eq( preset.park.page, KI.page, 'the page\'s preset itself is left alone' );

		// A travelling ride's current spell names a showman; the former park
		// stint clears it.
		const SELA = { types: [ 'coaster' ], parkNone: true, operator: 'Sela', rides: [ { page: 'Teststrecke', name: 'Teststrecke' } ] };
		const DP = { page: 'Dorney Park & Wildwater Kingdom', name: 'Dorney Park & Wildwater Kingdom' };
		const travelling = [
			{ present: true, parkNone: true, operator: 'Sela', rideName: 'Teststrecke' },
			{ present: false, park: DP, era: '1986–2008', rideName: 'Laser', isDefault: true }
		];
		const m2 = unwrap( Main.setup( vue.reactive( {
			mode: 'inplace', initialFiles: [], initialUrls: [], presetSubject: SELA, locations: travelling, subjectLabel: 'Teststrecke',
		} ), { emit: () => {} } ) );
		m2.addFiles( [ { id: 'x2' } ] );
		eq( [ m2.files[ 0 ].subject.park.page, m2.files[ 0 ].subject.operator, m2.files[ 0 ].subject.parkNone ],
			[ DP.page, null, false ], 'a park stint replaces the showman' );

		// Details reads the selection back off the photos, so a remount on Back
		// shows what the photos carry rather than resetting to the default.
		const Details = loadVue( 'image-wizard-details-stage.vue' );
		const emitted = [];
		const d = unwrap( Details.setup(
			vue.reactive( { files: m.files, subjectLabel: 'Firehawk', locations } ),
			{ emit: ( name ) => emitted.push( name ) }
		) );
		eq( d.selectedLocation, 1, 'the option shown is the one the photos carry' );
		eq( emitted.indexOf( 'set-location' ), -1, 'and nothing is pushed on setup' );
		const d2 = unwrap( Details.setup(
			vue.reactive( { files: [ { id: 'k', subject: preset } ], subjectLabel: 'Firehawk', locations } ),
			{ emit: () => {} }
		) );
		eq( d2.selectedLocation, 0, 'a photo switched back to today reads as today, nomination or not' );
		eq( [ d.locationLabel( locations[ 0 ] ), d.locationEra( locations[ 0 ] ) ], [ 'Kings Island', 'Now' ], 'current: place, then "Now"' );
		eq( [ d.locationLabel( locations[ 1 ] ), d.locationEra( locations[ 1 ] ) ], [ GL.name, '2001–2006' ], 'former: place, then era' );
		eq( d.locationLabel( travelling[ 0 ] ), 'with Sela', 'a showman names the spell' );
	}

	battery( 'dialog: onDone replaces the reload, after the purge' );
	{
		const Dialog = loadVue( 'image-wizard-dialog.vue' );
		const purged = [];
		let refreshed = 0, reloads = 0;
		apiStub.refreshAfterPublish = () => { refreshed++; return Promise.resolve(); };
		apiStub.purgeTitles = ( titles ) => { purged.push( ...titles ); return Promise.resolve(); };
		global.location = { reload: () => { reloads++; } };

		const dlg = unwrap( Dialog.setup( {}, { emit: () => {} } ) );
		const done = [];
		dlg.open( { files: [], subject: { type: 'coaster' }, page: 'Fire Runner', label: 'Fire Runner',
			onDone: ( rows ) => done.push( rows ) } );
		eq( dlg.title, 'Add a photo of Fire Runner', 'titled with the subject' );
		dlg.onPublished( [ { title: 'File:Fire Runner 2025.jpg' } ] );
		dlg.close( true );
		for ( let i = 0; i < 5; i++ ) { await tick(); }
		eq( refreshed, 1, 'it still waits for the Cargo rows' );
		eq( purged, [ 'Fire Runner' ], 'and purges the article' );
		eq( reloads, 0, 'but does not reload the page' );
		eq( done, [ [ { title: 'File:Fire Runner 2025.jpg' } ] ], 'it hands the caller what was published' );
		eq( [ dlg.isOpen, dlg.refreshing ], [ false, false ], 'and closes' );

		// The next run, opened without one, reloads as it always has.
		dlg.open( { files: [], subject: { type: 'coaster' }, page: 'Fire Runner', label: 'Fire Runner' } );
		dlg.onPublished( [ { title: 'File:Fire Runner 2025 02.jpg' } ] );
		dlg.close( true );
		for ( let i = 0; i < 5; i++ ) { await tick(); }
		eq( reloads, 1, 'without onDone it reloads' );
		eq( done.length, 1, 'and the last caller is not called again' );

		// Closing with nothing published calls nobody.
		dlg.open( { files: [], subject: { type: 'coaster' }, page: 'X', label: 'X', onDone: () => done.push( 'x' ) } );
		dlg.close( true );
		for ( let i = 0; i < 5; i++ ) { await tick(); }
		eq( [ done.length, reloads, dlg.isOpen ], [ 1, 1, false ], 'nothing published: it just closes' );
	}

	console.log( `\n${ pass } passed, ${ fail } failed` );
	process.exit( fail ? 1 : 0 );
}() );
