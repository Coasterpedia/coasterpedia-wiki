/*
 * The Deletion tab's logic and wiki calls, through the real patrol-api.js and a
 * small fake wiki that keeps its pages. The nominations are real ones, as they
 * were on 2027-01-01.
 *
 * Run:  node Gadgets/Patrol-harness/deletion_tests.js
 */
'use strict';
const assert = require( 'assert' );
const fs = require( 'fs' );
const path = require( 'path' );
const DIR = path.join( __dirname, '..', 'Patrol' );
const sig = ( u, when ) => `[[User:${ u }|${ u }]] ([[User talk:${ u }|talk]]) ${ when } (UTC)`;

const AFD = '{{archives}}\n==Deletion proposals==\n*[[Leap-The-Dips_(Lakemont_Park)]] [[User:ExampleHazel|ExampleHazel]] ([[User talk:ExampleHazel|Talk]])\n**Actually, this is probably good to keep. ' + sig( 'ExampleAdmin', '00:15, 1 December 2020' ) +
	'\n*File:Funspotareal.jpg, I remembered that it was actually taken by my dad, who I didn\'t get permission from. ' + sig( 'ExampleOak', '03:42, 4 February 2025' ) +
	'\n\n*[[Safari (Kennywood)]] is the same ride as [[Le Cachot]]\n\n*[[Tilt-A-Whirl (Indiana Beach)]] is same page as [[Tilt-A-Whirl (Indiana Beach; opened 1997)]]\n\n*[[Tongue]]: From what I can tell the only difference between this and [[cutback]] is that it\'s less than 180°.';
// title → revisions, newest first
let P;
function reset() {
	const r = ( revid, user, timestamp, text ) => ( { revid, user, timestamp, text } );
	P = {
		'Coasterpedia:Articles for deletion': [ r( 1, 'x', '2027-01-01T04:11:41Z', AFD ) ],
		'Safari (Kennywood)': [ r( 456102, 'ExampleBOT', '2026-09-13T20:20:33Z', '{{delete}}\n{{Infobox ride\n|name = Safari\n|opened = 1954\n}}\n\'\'\'Safari\'\'\' was' ),
			r( 368172, 'ExampleCedar', '2026-03-08T02:01:39Z', '{{delete}}\n{{Infobox ride\n}}' ), r( 360100, 'ExampleCedar', '2025-12-20T17:02:01Z', '{{Infobox ride\n}}' ), r( 350108, 'ExampleCedar', '2025-10-05T22:41:56Z', 'new' ) ],
		Tongue: [ r( 567193, 'ExampleElm', '2026-12-08T16:20:14Z', '{{delete|Worth merging with [[cutback]]? After all cutbacks are sometimes less than 180 degrees}}\nThe \'\'\'tongue\'\'\' is' ), r( 560510, 'ExampleElm', '2026-11-27T16:25:40Z', 'The tongue is' ), r( 84728, 'ExampleWillow', '2019-08-04T00:02:18Z', 'x' ) ],
		'Schöne Aussicht': [ r( 9, 'ExampleFir', '2026-11-25T00:00:00Z', '#REDIRECT [[Schoene Aussicht]]\n{{delete|Duplicate of [[Schoene Aussicht]], created by mistake}}' ), r( 8, 'ExampleFir', '2026-11-24T00:00:00Z', 'x' ) ],
		'File:Funspotareal.jpg': [ r( 20, 'ExampleOak', '2025-02-04T03:41:00Z', '{{Delete|reason=This photo was actually taken by my dad}}\n=={{int:filedesc}}==' ) ],
		'Category:Giant Inverted Boomerang': [ r( 21, 'ExampleCedar', '2026-01-24T16:02:16Z', '{{delete}}\n{{product category}}' ) ],
		'MediaWiki:Gadget-patrol-api.js': [ r( 22, 'Alex', '2026-09-23T00:00:00Z', '\'{{Delete|reason=\' + x + \'}}\'' ) ],
		'Via a template': [ r( 23, 'Alex', '2026-09-23T00:00:00Z', '{{Something nominated}}' ) ],
		Cutback: [ r( 30, 'x', '2026-01-01T00:00:00Z', 'A cutback is' ) ],
		'Zoomerang (Kennywood)': [ r( 31, 'ExampleCedar', '2025-12-20T16:59:42Z', '#REDIRECT [[Safari (Kennywood)]]' ) ],
		'Le Cachot': [ r( 32, 'x', '2026-01-01T00:00:00Z', 'Le Cachot' ) ]
	};
}
const NS = ( t ) => /^File:/.test( t ) ? 6 : /^Category:/.test( t ) ? 14 : /^MediaWiki:/.test( t ) ? 8 : 0;
const NOMINATED = [ 'Safari (Kennywood)', 'Tongue', 'Schöne Aussicht', 'File:Funspotareal.jpg', 'Category:Giant Inverted Boomerang', 'MediaWiki:Gadget-patrol-api.js', 'Via a template' ];
let sent = [], refuse = '', rev = 1000;
const row = ( r ) => ( { revid: r.revid, user: r.user, timestamp: r.timestamp, slots: { main: { content: r.text } } } );
function pageOf( title, p ) {
	const revs = P[ title ];
	if ( !revs ) { return { title, ns: NS( title ), missing: true }; }
	const list = p.rvdir === 'newer' ? revs.slice().reverse() : revs;
	return { title, pageid: 100 + Object.keys( P ).indexOf( title ), ns: NS( title ), redirect: /^#REDIRECT/.test( revs[ 0 ].text ) || undefined, revisions: list.slice( 0, p.rvlimit || 1 ).map( row ) };
}
function answer( p ) {
	if ( p.list === 'tags' ) { return { query: { tags: [] } }; }
	if ( p.list === 'allusers' ) { return { query: { allusers: [ { name: 'Alex' }, { name: 'ExampleAdmin' } ] } }; }
	if ( p.generator ) {
		assert.strictEqual( p.gcmtitle, 'Category:Candidates for deletion' );
		return { query: { pages: NOMINATED.filter( ( t ) => P[ t ] ).map( ( t ) => pageOf( t, p ) ) } };
	}
	if ( p.action === 'parse' && p.prop === 'sections' ) { return { parse: { sections: [ { index: '1', line: 'Other' }, { index: '2', line: 'Deletion discussion' } ] } }; }
	if ( /linkshere/.test( p.prop || '' ) ) {
		return { continue: { lhcontinue: 'x' }, query: { pages: [ { linkshere: [ {}, {} ], redirects: [ { title: 'Zoomerang (Kennywood)' } ], categoryinfo: { size: 4 }, fileusage: [ {} ] } ] } };
	}
	return { query: { pages: p.titles.split( '|' ).map( ( t ) => pageOf( p.redirects && t === 'cutback' ? 'Cutback' : t, p ) ) } };
}
global.mw = {
	config: { get: () => 'ExampleAdmin' },
	user: { getRights: () => Promise.resolve( [ 'patrol', 'delete' ] ) },
	Title: { newFromText: ( t ) => ( { getTalkPage: () => ( { getPrefixedText: () => NS( t ) === 6 ? t.replace( 'File:', 'File talk:' ) : NS( t ) === 14 ? t.replace( 'Category:', 'Category talk:' ) : 'Talk:' + t } ) } ) },
	Api: function () {
		this.get = ( p ) => Promise.resolve( answer( p ) );
		this.postWithEditToken = ( p ) => {
			if ( refuse && p.title === refuse ) { return { then: ( ok, no ) => no( 'protectedpage', { error: { info: 'This page is protected.' } } ) }; }
			sent.push( p );
			if ( p.action === 'delete' ) { delete P[ p.title ]; } else if ( p.section !== 'new' && p.text !== undefined ) { P[ p.title ].unshift( { revid: ++rev, user: 'ExampleAdmin', timestamp: new Date().toISOString(), text: p.text } ); }
			return Promise.resolve( {} );
		};
	}
};
const core = require( path.join( DIR, 'patrol-core.js' ) );
const api = require( path.join( DIR, 'patrol-api.js' ) );
let pass = 0, fail = 0;
async function t( name, fn ) {
	reset(); sent = []; refuse = '';
	try { await fn(); pass++; } catch ( e ) { fail++; console.log( 'FAIL ' + name + '\n  ' + ( e.stack || e ).split( '\n' ).slice( 0, 10 ).join( '\n  ' ) ); }
}
const of = ( items, title ) => items.filter( ( i ) => i.title === title )[ 0 ];
const NOW = Date.parse( '2027-01-01T12:00:00Z' );

( async function () {
	await t( 'the reason is read however it was written', () => {
		const r = ( s ) => core.deleteTag( s ).reason;
		assert.strictEqual( r( '{{delete|reason=only used once}}' ), 'only used once' );
		assert.strictEqual( r( '{{Delete|broad; see [[User talk:ExampleFir#Your new page|this]]}}' ), 'broad; see [[User talk:ExampleFir#Your new page|this]]' );
		assert.strictEqual( r( '{{delete|see https://x.y/?a=b}}' ), 'see https://x.y/?a=b' );
		assert.strictEqual( r( '{{delete}}' ), '' );
		assert.strictEqual( r( '{{delete|reason=}}' ), '' );
		assert.strictEqual( core.deleteTag( '{{Deleted ride|x}}' ), null );
	} );
	await t( 'taking the notice off leaves the rest of the page alone', () => {
		assert.strictEqual( core.dropDeleteTag( '{{delete|x}}\n\n{{nottobe|a}}text\n' ), '{{nottobe|a}}text\n' );
		assert.strictEqual( core.dropDeleteTag( '#REDIRECT [[A]]\n{{delete|x}}' ), '#REDIRECT [[A]]' );
		assert.strictEqual( core.dropDeleteTag( 'a\n{{delete}}\nb' ), 'a\nb' );
		assert.strictEqual( core.dropDeleteTag( 'nothing' ), null );
	} );
	await t( 'Articles for deletion is read for the page a line is about, not pages it mentions', () => {
		assert.strictEqual( core.afdEntry( AFD, 'Safari (Kennywood)' ), 'is the same ride as [[Le Cachot]]' );
		assert.strictEqual( core.afdEntry( AFD, 'Le Cachot' ), '' );
		assert.ok( /^I remembered .* permission from\.$/.test( core.afdEntry( AFD, 'File:Funspotareal.jpg' ) ) );
		assert.ok( /^From what I can tell/.test( core.afdEntry( AFD, 'Tongue' ) ) );
		assert.strictEqual( core.afdEntry( AFD, 'Leap-The-Dips (Lakemont Park)' ), '' );
	} );
	await t( 'a long wait reads in months or years', () => {
		const a = ( d ) => core.longAge( d, NOW );
		assert.deepStrictEqual( [ a( '2026-12-08T16:00:00Z' ), a( '2026-10-25T00:00:00Z' ), a( '2026-01-24T16:00:00Z' ), a( '2025-12-20T00:00:00Z' ), a( '2021-04-26T19:00:00Z' ) ], [ '24 days', '2 months', '11 months', '1 year', '5 years' ] );
	} );
	await t( 'the page that would stay comes from the reason\'s links', () => {
		assert.deepStrictEqual( core.linkedArticles( 'Worth merging with [[cutback]]? See [[User talk:ExampleFir#x]] and [[Coasterpedia:2022-10 Changes|our post]], [[Tongue]]', 'Tongue' ), [ 'Cutback' ] );
	} );
	let items;
	await t( 'every real nomination is listed, oldest first, with who, when and why', async () => {
		items = await api.fetchNominations();
		const l = core.nominationLists( items, NOW );
		assert.deepStrictEqual( l.decide.map( ( i ) => i.title ), [ 'File:Funspotareal.jpg', 'Category:Giant Inverted Boomerang', 'Safari (Kennywood)', 'Schöne Aussicht', 'Tongue' ] );
		const s = of( items, 'Safari (Kennywood)' );
		assert.deepStrictEqual( [ s.nominator, s.nominated, s.fromAfd ], [ 'ExampleCedar', '2026-03-08T02:01:39Z', true ], 'a bot\'s later edit isn\'t the nomination' );
		assert.strictEqual( core.nominationLine( s, NOW ), 'ExampleCedar · is the same ride as Le Cachot' );
		assert.strictEqual( core.nominationLine( of( items, 'Category:Giant Inverted Boomerang' ), NOW ), 'ExampleCedar · No reason given' );
		assert.strictEqual( of( items, 'Schöne Aussicht' ).redirectTo, 'Schoene Aussicht' );
		assert.ok( of( items, 'Tongue' ).afd, 'both reasons are kept when there are two' );
	} );
	await t( 'redirecting points the old redirects at the new page too', async () => {
		const missed = await api.redirectNominated( of( items, 'Safari (Kennywood)' ), 'Le Cachot', [ 'Zoomerang (Kennywood)' ] );
		assert.deepStrictEqual( sent.map( ( p ) => [ p.title, p.text ] ), [ [ 'Safari (Kennywood)', '#REDIRECT [[Le Cachot]]' ], [ 'Zoomerang (Kennywood)', '#REDIRECT [[Le Cachot]]' ] ] );
		assert.deepStrictEqual( missed, [] );
	} );
	await t( 'a redirect that can\'t be changed is reported, and the rest stands', async () => {
		refuse = 'Zoomerang (Kennywood)';
		assert.deepStrictEqual( await api.redirectNominated( of( items, 'Safari (Kennywood)' ), 'Le Cachot', [ refuse ] ), [ refuse ] );
	} );
	await t( 'deleting logs the reason, and takes the redirects when asked', async () => {
		await api.deleteNominated( of( items, 'Safari (Kennywood)' ), 'The same ride as Le Cachot', [ 'Zoomerang (Kennywood)' ] );
		assert.deepStrictEqual( sent.map( ( p ) => [ p.action, p.title, p.reason ] ), [
			[ 'delete', 'Safari (Kennywood)', 'The same ride as Le Cachot' ], [ 'delete', 'Zoomerang (Kennywood)', 'Redirect to a deleted page, Safari (Kennywood)' ] ] );
	} );
	await t( 'keeping takes off only the notice', async () => {
		await api.keepNominated( of( items, 'Tongue' ), 'RCDB lists it separately' );
		assert.strictEqual( sent[ 0 ].text, 'The \'\'\'tongue\'\'\' is' );
		assert.ok( /RCDB lists it separately$/.test( sent[ 0 ].summary ) );
	} );
	await t( 'nothing is done to a page someone has changed or deleted since', async () => {
		P.Tongue.unshift( { revid: 999999, user: 'ExampleElm', timestamp: '2027-01-01T11:00:00Z', text: 'improved' } );
		await assert.rejects( api.deleteNominated( of( items, 'Tongue' ), 'x', [] ), /changed since this loaded/ );
		await assert.rejects( api.redirectNominated( of( items, 'Tongue' ), 'Cutback', [] ), /changed since/ );
		await assert.rejects( api.keepNominated( of( items, 'Tongue' ), 'x' ), /changed since/ );
		delete P.Tongue;
		await assert.rejects( api.keepNominated( of( items, 'Tongue' ), 'x' ), /has been deleted/ );
		assert.strictEqual( sent.length, 0 );
	} );
	await t( 'asking opens a discussion; a reply, or two weeks, brings it back', async () => {
		await api.discussNomination( of( items, 'Tongue' ), 'Should it go?' );
		assert.deepStrictEqual( [ sent[ 0 ].title, sent[ 0 ].section, sent[ 0 ].sectiontitle ], [ 'Talk:Tongue', 'new', 'Deletion discussion' ] );
		assert.ok( /^Should it go\? ~{4}$/.test( sent[ 0 ].text ) );
		const ask = '== Deletion discussion ==\nShould it go? ' + sig( 'ExampleAdmin', '09:00, 30 December 2026' );
		P[ 'Talk:Tongue' ] = [ { revid: 50, user: 'ExampleAdmin', timestamp: '2026-12-30T09:00:00Z', text: ask } ];
		let it = of( await api.fetchNominations(), 'Tongue' );
		assert.strictEqual( core.nominationState( it, NOW ), 'talk' );
		assert.strictEqual( core.nominationState( it, NOW + 14 * 86400000 ), 'decide' );
		assert.strictEqual( core.nominationLine( it, NOW + 14 * 86400000 ), 'No replies for two weeks' );
		P[ 'Talk:Tongue' ][ 0 ].text = ask + '\n:Yes, merge it. ' + sig( 'Loch Ness', '10:00, 31 December 2026' );
		it = of( await api.fetchNominations(), 'Tongue' );
		assert.strictEqual( core.nominationState( it, NOW ), 'decide' );
		assert.strictEqual( core.nominationLine( it, NOW ), 'Loch Ness replied: Yes, merge it.' );
		sent = [];
		await api.discussNomination( it, 'Will do.\nThanks' );
		assert.strictEqual( sent[ 0 ].section, '2' );
		assert.ok( /^\n:Will do\. Thanks ~{4}$/.test( sent[ 0 ].appendtext ) );
	} );
	await t( 'a discussion from an earlier nomination doesn\'t count', async () => {
		P[ 'Talk:Tongue' ] = [ { revid: 50, user: 'ExampleAdmin', timestamp: 'x', text: '== Deletion discussion ==\nOld one. ' + sig( 'ExampleAdmin', '09:00, 30 December 2021' ) } ];
		assert.strictEqual( of( await api.fetchNominations(), 'Tongue' ).discussion, null );
	} );
	await t( 'what depends on a page, and the page a link leads to', async () => {
		assert.deepStrictEqual( await api.dependents( 'Safari (Kennywood)', 0 ), { links: 2, more: true, redirects: [ 'Zoomerang (Kennywood)' ], members: 4, used: 1 } );
		assert.strictEqual( ( await api.redirectTarget( 'cutback' ) ).title, 'Cutback' );
		assert.strictEqual( await api.redirectTarget( 'No such page' ), null );
		assert.strictEqual( await api.createdBy( 'Tongue' ), 'ExampleWillow' );
	} );
	await t( 'a nomination message stays in a section of its own', async () => {
		await api.sendMessage( 'ExampleCedar', { text: 'a', labels: [ 'Deletion nomination' ], page: 'Tongue', heading: 'Your nomination of Tongue', join: false } );
		assert.strictEqual( sent[ 0 ].sectiontitle, 'Your nomination of Tongue' );
		assert.strictEqual( api.joinsEarlier( 'ExampleCedar' ), null );
	} );
	// The wiki reads templates in .js and .css pages, comments included; .vue pages it leaves alone.
	await t( 'no gadget file writes the template out, which would nominate the file itself', () => {
		fs.readdirSync( DIR ).filter( ( f ) => /\.(js|css)$/.test( f ) ).forEach( ( f ) => {
			assert.ok( !/\{\{\s*delete\s*[|}]/i.test( fs.readFileSync( path.join( DIR, f ), 'utf8' ) ), f );
		} );
	} );
	console.log( `\n${ pass } passed, ${ fail } failed` );
	process.exit( fail ? 1 : 0 );
}() );
