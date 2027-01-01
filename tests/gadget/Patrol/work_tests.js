/*
 * The Needs work view's logic and wiki calls: whose turn each note is, and what
 * gets written back. The talk pages are real ones, as they were on 2027-01-01.
 * The api half runs the real patrol-api.js against a small fake wiki that
 * keeps its pages, so a write can be read back.
 *
 * Run:  node Gadgets/Patrol-harness/work_tests.js
 */
'use strict';
const assert = require( 'assert' );
const path = require( 'path' );

const sig = ( u, when ) => `[[User:${ u }|${ u }]] ([[User talk:${ u }|talk]]) ${ when } (UTC)`;
const lach = ( when ) => `[[User:ExampleAdmin|ExampleAdmin]] ([[User talk:ExampleAdmin|Talk]] | [[Special:Contributions/ExampleAdmin|contribs]]) ${ when } (UTC)`;
const box = ( o ) => '{{Needs work\n' + Object.keys( o ).map( ( k ) => `|${ k } = ${ o[ k ] }` ).join( '\n' ) + '\n}}';

const TALK = {
	// Asked a question on 13 November; nobody answered.
	'Talk:Africa Cruise (Nigloland)': '== Needs work (11 November 2026) ==\n\n' +
		box( { reason: 'source', note: 'Please add a source for Mack Rides\' involvement.', user: 'ExampleIvy', revs: '403597-543037', by: 'ExampleAdmin', date: '2026-11-11' } ) +
		'\n' + lach( '18:40, 11 November 2026' ) + '\n:Fixed, ready for review. source added ' + sig( 'ExampleIvy', '01:41, 12 November 2026' ) +
		'\n::Hello @[[User:ExampleIvy|ExampleIvy]], sorry to be picky. Have you found anywhere else? Thanks again ' + lach( '19:19, 12 November 2026' ) +
		'\n:::Is Pretparken better? ' + sig( 'ExampleIvy', '02:45, 13 November 2026' ),
	// A reply over several lines, signed by hand as well.
	'Talk:Fyren': '== Needs work (26 September 2026) ==\n\n' + box( { reason: 'source', note: '', user: 'ExampleAsh', revs: '389300-459058', by: 'Alex', date: '2026-09-26' } ) +
		'\n' + sig( 'Alex', '15:30, 26 September 2026' ) + '\n:Fixed, ready for review. Added a source. ' + sig( 'ExampleAsh', '07:12, 30 September 2026' ) +
		'\n:Not fixed yet. Hello, we need a bit more than an old map please. ' + lach( '11:21, 3 October 2026' ) +
		'\n::Hey ExampleAdmin. I tried to find a source.\n::It`s also not on the park map.\n::I don`t really know what I should do. ExampleAsh ' + sig( 'ExampleAsh', '11:24, 5 October 2026' ),
	// Claimed as fixed.
	'Talk:Mustekala (Linnanmäki no.1)': '== Needs work (26 September 2026) ==\n\n' +
		box( { reason: 'source', note: '', user: 'ExampleMaple', revs: '454580-460820', by: 'Alex', date: '2026-09-26', fixed: '2026-11-09', fixedby: 'ExampleAsh' } ) +
		'\n' + sig( 'Alex', '15:13, 26 September 2026' ) + '\n:Fixed, ready for review. ' + sig( 'ExampleAsh', '11:38, 9 November 2026' ),
	// Somebody wrote under a heading of their own.
	'Talk:Under The Sea (Gillette Shows)': '== Needs work (27 September 2026) ==\n\n' + box( { reason: 'source', note: '', user: 'ExampleLarch', revs: '0-399618', by: 'Alex', date: '2026-09-27' } ) +
		'\n' + sig( 'Alex', '08:55, 27 September 2026' ) + '\n\n== Rainbow Rocks ==\n\nThe ride exists.\n\nhttps://www.gilletteshows.biz/family_rides.htm\n\nBut I couldn\'t find any mention of it being renamed. ' +
		sig( 'ExamplePine', '04:26, 3 November 2026' ),
	// Only a patroller has answered.
	'Talk:Tai Po Swimming Pool': '== Needs work (3 October 2026) ==\n\n' + box( { reason: 'source', note: 'Please add a source for KANAB.', user: 'ExampleOlive', revs: '463727-470238', by: 'ExampleAdmin', date: '2026-10-03' } ) +
		'\n' + lach( '21:23, 3 October 2026' ) + '\n\n:I managed to find a source for the slides. Thanks! ' + lach( '21:54, 3 October 2026' ),
	// Noted, then the editor carried on.
	'Talk:Log Chute': '== Needs work (23 September 2026) ==\n\n' + box( { reason: 'source', note: 'Please add a source', user: 'ExampleHolly', revs: '453868-465424', by: 'ExampleAdmin', date: '2026-09-23' } ) +
		'\n' + lach( '17:34, 23 September 2026' ),
	// From before notes were signed.
	'Talk:Nopuko Air Coaster': '== Needs work (24 September 2026) ==\n\n' + box( { reason: 'source', note: '', user: 'ExampleHolly', revs: '382651-464855', by: 'ExampleAdmin', date: '2026-09-24' } ),
	// A page with two notes, the first one done.
	'Talk:Two notes': '== Needs work (1 October 2026) ==\n' + box( { reason: 'source', by: 'Alex', date: '2026-10-01', done: '2026-10-02', doneby: 'Alex' } ) + '\n' + sig( 'Alex', '10:00, 1 October 2026' ) +
		'\n\n== Needs work (5 October 2026) ==\n' + box( { reason: 'type', note: 'Which [[Chance]] model?', user: 'X', revs: '1-2', by: 'Alex', date: '2026-10-05' } ) + '\n' + sig( 'Alex', '10:00, 5 October 2026' ) +
		'\n\n== Another thread ==\nHello. ' + sig( 'Visitor', '10:00, 1 January 2026' ),
	'Talk:Gone': '== Needs work (5 October 2026) ==\n' + box( { reason: 'source', user: 'X', revs: '1-2', by: 'Alex', date: '2026-10-05' } ) + '\n' + sig( 'Alex', '10:00, 5 October 2026' )
};
const rev = ( revid, user, timestamp, tags ) => ( { revid, user, timestamp, tags: tags || [], content: 'text ' + revid } );
const REVS = {
	'Africa Cruise (Nigloland)': [ rev( 562209, 'ArchiveBot', '2026-11-29T21:50:10Z' ), rev( 543300, 'ExampleIvy', '2026-11-13T02:40:00Z' ), rev( 543037, 'ExampleIvy', '2026-11-10T00:00:00Z' ) ],
	Fyren: [ rev( 474574, 'ExampleAdmin', '2026-10-05T22:22:25Z' ), rev( 472528, 'ExampleAdmin', '2026-10-03T11:20:02Z' ), rev( 470316, 'ExampleAsh', '2026-10-01T14:55:07Z' ), rev( 459058, 'ExampleAsh', '2026-09-16T10:41:59Z' ) ],
	'Mustekala (Linnanmäki no.1)': [ rev( 540422, 'ArchiveBot', '2026-11-09T17:39:46Z' ), rev( 540202, 'ExampleAsh', '2026-11-09T11:38:52Z' ), rev( 474656, 'ExampleAsh', '2026-10-06T10:40:22Z' ), rev( 460820, 'ExampleMaple', '2026-09-19T14:11:53Z' ) ],
	'Under The Sea (Gillette Shows)': [ rev( 559936, 'ExampleCedar', '2026-11-26T17:37:42Z' ), rev( 399618, 'ExampleLarch', '2026-07-06T00:00:00Z' ) ],
	'Tai Po Swimming Pool': [ rev( 473610, 'ArchiveBot', '2026-10-04T03:47:58Z' ), rev( 470238, 'ExampleOlive', '2026-10-01T00:00:00Z' ) ],
	'Log Chute': [ rev( 569269, 'ExampleHolly', '2026-12-18T06:10:22Z' ), rev( 465424, 'ExampleHolly', '2026-09-23T01:45:57Z' ) ],
	'Nopuko Air Coaster': [ rev( 488963, 'Vandal', '2026-10-13T09:22:46Z', [ 'mw-reverted' ] ), rev( 464855, 'ExampleHolly', '2026-09-22T00:00:00Z' ) ],
	'Two notes': [ rev( 2, 'X', '2026-10-05T09:00:00Z' ) ]
};
REVS[ 'Log Chute' ][ 0 ].content = 'text <ref>https://www.mallofamerica.com/rides</ref>';

// ── the fake wiki ───────────────────────────────────────────────────────────
let sent = [], asked = [], staffFails = false;
function pageOf( title, p ) {
	if ( TALK[ title ] !== undefined ) {
		return { title, revisions: [ { timestamp: 'T', slots: { main: { content: TALK[ title ] } } } ] };
	}
	let revs = REVS[ title ];
	if ( !revs ) { return { title, missing: true }; }
	if ( p.rvend ) { revs = revs.filter( ( r ) => r.timestamp >= p.rvend ); }
	if ( p.rvstart ) { revs = revs.filter( ( r ) => Date.parse( r.timestamp ) <= Date.parse( p.rvstart ) ); }
	return { title, revisions: revs.slice( 0, p.rvlimit || 1 ).map( ( r ) => Object.assign( { slots: { main: { content: r.content } } }, r ) ) };
}
function answer( p ) {
	asked.push( p );
	if ( p.list === 'tags' ) { return { query: { tags: [] } }; }
	if ( p.list === 'allusers' ) { return { query: { allusers: [ { name: 'Alex' }, { name: 'ExampleAdmin' } ] } }; }
	if ( p.generator === 'categorymembers' ) {
		assert.strictEqual( p.gcmtitle, 'Category:Articles needing work' );
		// The second part lists a page again without its text, as a continued query does.
		const all = Object.keys( TALK );
		return p.gcmcontinue ? { query: { pages: all.slice( 4 ).map( ( t ) => pageOf( t, p ) ).concat( { title: all[ 0 ] } ) } } :
			{ continue: { gcmcontinue: 'x' }, query: { pages: all.slice( 0, 4 ).map( ( t ) => pageOf( t, p ) ) } };
	}
	if ( p.action === 'compare' ) { return { compare: { body: `<tr><td>${ p.fromrev }→${ p.torev }</td></tr>` } }; }
	return { query: { pages: p.titles.split( '|' ).map( ( t ) => pageOf( t, p ) ) } };
}
global.mw = {
	config: { get: () => 'ExampleAdmin' },
	user: { getRights: () => Promise.resolve( [ 'patrol' ] ) },
	Title: { newFromText: ( t ) => ( { getSubjectPage: () => ( { getPrefixedText: () => t.replace( /^Talk:/, '' ).replace( /^Draft talk:/, 'Draft:' ) } ) } ) },
	Api: function () {
		this.get = ( p ) => staffFails && p.list === 'allusers' ? { then: ( ok, no ) => no( 'permissiondenied', {} ) } : Promise.resolve( answer( p ) );
		this.postWithEditToken = ( p ) => { sent.push( p ); TALK[ p.title ] = p.text; return Promise.resolve( {} ); };
	}
};
const core = require( path.join( __dirname, '..', 'Patrol', 'patrol-core.js' ) );
const api = require( path.join( __dirname, '..', 'Patrol', 'patrol-api.js' ) );

let pass = 0, fail = 0;
async function t( name, fn ) {
	sent = []; asked = [];
	try {
		await fn(); pass++;
	} catch ( e ) {
		fail++; console.log( 'FAIL ' + name + '\n  ' + ( e.stack || e ).split( '\n' ).slice( 0, 12 ).join( '\n  ' ) );
	}
}
const of = ( items, title ) => items.filter( ( i ) => i.title === title )[ 0 ];
const NIG = 'Africa Cruise (Nigloland)';

( async function () {
	await t( 'comments: signer, time and words, with mentions left in and the signature out', () => {
		const c = core.talkComments( TALK[ 'Talk:' + NIG ] );
		assert.deepStrictEqual( c.map( ( x ) => x.user ), [ 'ExampleAdmin', 'ExampleIvy', 'ExampleAdmin', 'ExampleIvy' ] );
		assert.strictEqual( c[ 3 ].text, 'Is Pretparken better?' );
		assert.strictEqual( c[ 3 ].time, '2026-11-13T02:45:00.000Z' );
		assert.ok( /^Hello @\[\[User:ExampleIvy\|ExampleIvy\]\], sorry/.test( c[ 2 ].text ) && /Thanks again$/.test( c[ 2 ].text ) );
	} );
	await t( 'comments: one over several lines stays one, without its indents', () => {
		const c = core.talkComments( TALK[ 'Talk:Fyren' ] ).pop();
		assert.strictEqual( c.text, 'Hey ExampleAdmin. I tried to find a source.\nIt`s also not on the park map.\nI don`t really know what I should do. ExampleAsh' );
	} );
	await t( 'text bits: links come out as links, never as HTML', () => {
		assert.deepStrictEqual( core.textBits( 'Which [[Chance|maker]]? See https://a.b/c. <b>x</b> [https://d.e Site] [[:File:X.jpg]]' ), [
			{ text: 'Which ' }, { text: 'maker', page: 'Chance' }, { text: '? See ' }, { text: 'https://a.b/c', url: 'https://a.b/c' },
			{ text: '. <b>x</b> ' }, { text: 'Site', url: 'https://d.e' }, { text: ' ' }, { text: 'File:X.jpg', page: 'File:X.jpg' }
		] );
		assert.deepStrictEqual( core.textBits( '[javascript:alert(1) x]' ), [ { text: '[javascript:alert(1) x]' } ] );
	} );

	let items;
	await t( 'every open note lands in the right list', async () => {
		items = await api.fetchWork();
		const l = core.workLists( items );
		assert.deepStrictEqual( l.check.map( ( i ) => i.title ), [ 'Mustekala (Linnanmäki no.1)' ] );
		// Oldest first: 5 Oct (deleted article's note, then the Fyren reply), 3 Nov, 13 Nov, 18 Dec.
		assert.deepStrictEqual( l.since.map( ( i ) => i.title ), [ 'Gone', 'Fyren', 'Under The Sea (Gillette Shows)', NIG, 'Log Chute' ] );
		assert.deepStrictEqual( l.wait.map( ( i ) => i.title ), [ 'Nopuko Air Coaster', 'Tai Po Swimming Pool', 'Two notes' ] );
	} );
	await t( 'each row says what happened', () => {
		assert.strictEqual( core.workLine( of( items, 'Mustekala (Linnanmäki no.1)' ) ), 'ExampleAsh says it\'s fixed' );
		assert.strictEqual( core.workLine( of( items, NIG ) ), 'ExampleIvy replied' );
		assert.strictEqual( core.workLine( of( items, 'Log Chute' ) ), 'ExampleHolly edited it' );
		assert.strictEqual( core.workLine( of( items, 'Gone' ) ), 'The article has gone' );
		assert.strictEqual( core.workLine( of( items, 'Nopuko Air Coaster' ) ), 'From ExampleHolly\'s edits' );
		assert.strictEqual( of( items, 'Under The Sea (Gillette Shows)' ).elsewhere[ 0 ].heading, 'Rainbow Rocks' );
	} );
	await t( 'the clock starts from a patroller\'s last reply, so earlier edits aren\'t news', () => {
		assert.strictEqual( of( items, 'Fyren' ).base, '2026-10-03T11:21:00.000Z' );
		assert.strictEqual( of( items, 'Fyren' ).edit, null, 'the 1 October edit was answered on the 3rd' );
		assert.strictEqual( of( items, 'Two notes' ).elsewhere.length, 0, 'a thread older than the note isn\'t either' );
	} );
	await t( 'bots, patrollers and reverted edits aren\'t news', () => {
		assert.strictEqual( of( items, 'Tai Po Swimming Pool' ).edit, null );
		assert.strictEqual( of( items, 'Nopuko Air Coaster' ).edit, null );
	} );
	await t( 'history is only read for articles edited since', async () => {
		await api.fetchWork();
		const h = asked.filter( ( p ) => p.rvend ).map( ( p ) => p.titles );
		assert.ok( h.indexOf( 'Two notes' ) === -1 && h.indexOf( 'Log Chute' ) !== -1, h.join() );
	} );

	await t( 'the change runs from the article as the patroller last saw it', async () => {
		let c = await api.workChange( of( items, 'Log Chute' ) );
		assert.deepStrictEqual( [ c.from, c.to ], [ 465424, 569269 ] );
		assert.ok( /465424→569269/.test( c.diff ) );
		assert.strictEqual( c.added[ 0 ].host, 'mallofamerica.com' );
		c = await api.workChange( of( items, 'Fyren' ) );
		assert.strictEqual( c.from, 472528 );
		c = await api.workChange( of( items, 'Two notes' ) );
		assert.strictEqual( c.diff, null, 'nothing changed' );
		assert.strictEqual( c.to, 2 );
	} );

	await t( 'a reply goes under the note and hands it back to the editor', async () => {
		const it = of( items, NIG );
		await api.replyNote( it.talk, it.note, 'Yes, that works. Please add it.' );
		assert.ok( /02:45, 13 November 2026 \(UTC\)\n:Yes, that works\. Please add it\. ~{4}$/.test( sent[ 0 ].text ) );
		assert.strictEqual( sent[ 0 ].summary, 'Needs work: reply' );
		TALK[ it.talk ] = TALK[ it.talk ].replace( /~{4}$/, lach( '12:00, 1 January 2027' ) );
		const again = of( await api.fetchWork(), NIG );
		assert.strictEqual( core.workState( again ), 'wait' );
	} );
	await t( 'not yet clears the claim, and the note waits again', async () => {
		const it = of( items, 'Mustekala (Linnanmäki no.1)' );
		await api.notYet( it.talk, it.note, 'The link is to a "Bot Verification" page.' );
		assert.ok( !/fixed\s*=/.test( sent[ 0 ].text ) && /:Not fixed yet\. The link is/.test( sent[ 0 ].text ) );
	} );
	await t( 'mark done with a reply, on a note nobody had claimed', async () => {
		const it = of( items, 'Fyren' );
		await api.markDone( it.talk, it.note, 'Thanks, the map will do.' );
		assert.ok( /\|doneby\s*= ExampleAdmin/.test( sent[ 0 ].text ) && /:Thanks, the map will do\. ~{4}$/.test( sent[ 0 ].text ) );
	} );
	await t( 'mark done without one leaves the thread alone', async () => {
		const it = of( items, 'Log Chute' );
		await api.markDone( it.talk, it.note, '' );
		assert.ok( !/~{4}/.test( sent[ 0 ].text ) && /\|done\s*= \d{4}/.test( sent[ 0 ].text ) );
	} );
	await t( 'a note that has moved on the page is refused, not guessed at', async () => {
		const it = of( items, 'Two notes' );
		TALK[ it.talk ] = '== Needs work ==\n' + box( { reason: 'source', by: 'ExampleAdmin', date: '2026-12-30' } ) + '\n\n' + TALK[ it.talk ];
		await assert.rejects( api.markDone( it.talk, it.note, '' ), /changed since this loaded/ );
		assert.strictEqual( sent.length, 0 );
	} );
	await t( 'without the patroller list, bots still go by name and people don\'t', async () => {
		delete require.cache[ require.resolve( '../Patrol/patrol-api.js' ) ];
		staffFails = true;
		const api2 = require( '../Patrol/patrol-api.js' );
		const it = of( await api2.fetchWork(), 'Tai Po Swimming Pool' );
		assert.strictEqual( core.workState( it ), 'wait' );
	} );

	console.log( `\n${ pass } passed, ${ fail } failed` );
	process.exit( fail ? 1 : 0 );
}() );
