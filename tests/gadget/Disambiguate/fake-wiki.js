/*
 * A fake wiki for the Disambiguate dialog, shared by dialog_tests.js (node)
 * and preview.html (browser). Holds Multifom as it stood on 2026-10-04 before
 * it was disambiguated by hand, and answers the API calls the dialog makes:
 * backlinks, revisions, existence, move, edit, purge.
 *
 * Links are worked out the way the wiki does it: a page links to whatever its
 * wikitext names (wikilinks and Image documentation's attraction=), plus what
 * its navplate rendered the last time it was parsed — so a navplate keeps
 * pointing at the old title after the move until the page is purged.
 */
( function ( root ) {
	'use strict';

	function makeFakeWiki( wt, opts ) {
		opts = opts || {};
		const log = [];
		const say = opts.say || function () {};
		let nextId = 89000;
		const pages = {}; // title → { id, ns, text }
		const rendered = {}; // title → navplate targets as last parsed

		function nsOf( title ) {
			const m = /^(Talk|User|User talk|File|Template|Category):/.exec( title );
			return m ? { Talk: 1, User: 2, 'User talk': 3, File: 6, Template: 10, Category: 14 }[ m[ 1 ] ] : 0;
		}
		function put( title, text ) {
			if ( pages[ title ] ) { pages[ title ].text = text; } else {
				pages[ title ] = { id: nextId++, ns: nsOf( title ), text: text };
			}
		}
		function isRedirect( title ) {
			return /^#REDIRECT/i.test( ( pages[ title ] || {} ).text || '' );
		}
		// What Cargo says is at the park: every page with this park's infobox.
		function atPark() {
			return Object.keys( pages ).filter( function ( t ) {
				return /\|park\s*=\s*\[\[Zolotaya Bukhta\]\]/.test( pages[ t ].text ) && /\{\{Navplate park\}\}/.test( pages[ t ].text );
			} );
		}
		function parse( title ) {
			if ( /\{\{Navplate park\}\}/.test( ( pages[ title ] || {} ).text || '' ) ) {
				rendered[ title ] = atPark().filter( function ( t ) { return t !== title; } );
			} else {
				delete rendered[ title ];
			}
		}

		const SIBLINGS = [ 'Black Hole (Zolotaya Bukhta)', 'Boomerang (Zolotaya Bukhta)', 'Kosichka', 'Windigo (Zolotaya Bukhta)',
			'Freefall (Zolotaya Bukhta; opened 2004)', 'Tabagan' ];
		const MULTIFOM = '{{Infobox water slide\n|name         = Multifom\n|park         = [[Zolotaya Bukhta]]\n' +
			'|country      = Russia\n|status       = defunct\n|opened       = 2004\n|closed       = 2018\n' +
			'|replacement  = [[Windigo (Zolotaya Bukhta)|Windigo]]\n}}\n\'\'\'Multifom\'\'\' was a 5-lane [[body]] [[racer]] ' +
			'water slide at [[Zolotaya Bukhta]].\n\n{{Navplate park}}';
		put( 'Multifom', MULTIFOM );
		SIBLINGS.forEach( function ( t ) {
			put( t, '{{Infobox water slide\n|name = ' + t.replace( / \(.*/, '' ) + '\n|park = [[Zolotaya Bukhta]]\n}}\n' +
				( t === 'Windigo (Zolotaya Bukhta)' ? 'It replaced [[Multifom]] in 2018.\n' : '' ) + '{{Navplate park}}' );
		} );
		put( 'Zolotaya Bukhta', '{{Infobox park\n|country = Russia\n}}\n{| class="wikitable"\n|-\n|[[Mammoth Tusks (Zolotaya Bukhta; opened 2011)|Mammoth Tusks]]\n|-\n|[[Multifom]]\n|{{unknown}}\n|[[Body]]\n|}' );
		[ '01', '2013 01', '2005 01' ].forEach( function ( n ) {
			put( 'File:Multifom (Zolotaya Bukhta) ' + n + '.jpg', '{{Image documentation\n|description=[[Multifom]] at [[Zolotaya Bukhta]]\n' +
				'|attraction=Multifom\n|park=Zolotaya Bukhta\n|type=Water slide\n}}' );
		} );
		put( 'File:Kamikaze & Freefall & Multifom & Kosichka (Zolotaya Bukhta) 2013 01.jpg', '{{Image documentation\n' +
			'|description=[[Kamikaze (Zolotaya Bukhta; opened 2009)|Kamikaze]], [[Freefall (Zolotaya Bukhta; opened 2009)|Freefall]], ' +
			'[[Multifom]], [[Kosichka]] at [[Zolotaya Bukhta]]\n|attraction=Kamikaze (Zolotaya Bukhta; opened 2009)#' +
			'Freefall (Zolotaya Bukhta; opened 2009)#Multifom#Kosichka\n|park=Zolotaya Bukhta\n}}' );
		put( 'Multi-fom', '#REDIRECT [[Multifom]]' );
		put( 'User talk:ExampleAdmin', 'Made [[Multifom]] tonight. Alex' );
		put( 'Zolotaya Bukhta (Gelendzhik)', 'taken' ); // so a typed title can collide
		Object.keys( pages ).forEach( parse );

		function linksFrom( title ) {
			const pg = pages[ title ];
			const out = new Set( rendered[ title ] || [] );
			const re = /\[\[\s*:?([^[\]|#\n]*)/g;
			let m;
			while ( ( m = re.exec( pg.text ) ) ) { out.add( wt.normTitle( m[ 1 ] ) ); }
			const att = /\|\s*attraction\s*=([^\n|}]*)/.exec( pg.text );
			if ( att ) { att[ 1 ].split( '#' ).forEach( function ( a ) { out.add( wt.normTitle( a ) ); } ); }
			return out;
		}

		function backlinks( target ) {
			return Object.keys( pages ).filter( function ( t ) { return t !== target && linksFrom( t ).has( target ); } )
				.map( function ( t ) {
					const r = { pageid: pages[ t ].id, ns: pages[ t ].ns, title: t };
					if ( isRedirect( t ) ) { r.redirect = true; }
					return r;
				} );
		}

		function byId( id ) {
			return Object.keys( pages ).filter( function ( t ) { return String( pages[ t ].id ) === String( id ); } )[ 0 ];
		}

		// mw.Api's jQuery promises: then( ok, fail( code, data ) ).
		function jq( value, code, info ) {
			const delay = opts.delay || 0;
			return { then: function ( ok, fail ) {
				return new Promise( function ( r ) { setTimeout( r, delay ); } ).then( function () {
					return code ? fail( code, { error: { code: code, info: info || code } } ) : ok( value );
				} );
			} };
		}

		function Api() {}
		Api.prototype.get = function ( p ) {
			log.push( { get: p } );
			if ( p.list === 'backlinks' ) {
				return jq( { query: { backlinks: backlinks( wt.normTitle( p.bltitle ) ) } } );
			}
			if ( p.pageids ) {
				return jq( { query: { pages: String( p.pageids ).split( '|' ).map( function ( id ) {
					const t = byId( id );
					return { pageid: Number( id ), title: t, revisions: [ { slots: { main: { content: pages[ t ].text } } } ] };
				} ) } } );
			}
			const titles = String( p.titles ).split( '|' );
			return jq( { query: { pages: titles.map( function ( t ) {
				if ( !pages[ t ] ) { return { title: t, missing: true }; }
				const out = { pageid: pages[ t ].id, title: t };
				if ( p.prop === 'revisions' ) { out.revisions = [ { slots: { main: { content: pages[ t ].text } } } ]; }
				return out;
			} ) } } );
		};
		Api.prototype.postWithToken = function ( token, p ) {
			log.push( { post: p } );
			if ( p.action === 'move' ) {
				if ( opts.failMove ) { return jq( null, opts.failMove, 'The page is move-protected.' ); }
				if ( pages[ p.to ] ) { return jq( null, 'articleexists' ); }
				pages[ p.to ] = pages[ p.from ];
				delete pages[ p.from ];
				const leftRedirect = !p.noredirect;
				if ( leftRedirect ) { put( p.from, '#REDIRECT [[' + p.to + ']]' ); }
				say( '── MOVE ' + p.from + ' → ' + p.to + ( leftRedirect ? ' (redirect left)' : '' ) + '\n   ' + p.reason );
				return jq( { move: { from: p.from, to: p.to, redirectcreated: leftRedirect } } );
			}
			return jq( {} );
		};
		Api.prototype.postWithEditToken = function ( p ) {
			log.push( { post: p } );
			if ( p.createonly && pages[ p.title ] ) { return jq( null, 'articleexists' ); }
			put( p.title, p.text );
			parse( p.title );
			say( '── WRITE ' + p.title + '\n   ' + p.summary + '\n' + p.text );
			return jq( { edit: { result: 'Success' } } );
		};
		Api.prototype.edit = function ( title, fn ) {
			const params = fn( { content: pages[ title ].text } );
			log.push( { edit: title, params: params } );
			const changed = params.text !== pages[ title ].text;
			put( title, params.text );
			parse( title );
			say( '── EDIT ' + title + ( changed ? '' : ' (no change)' ) + '\n   ' + params.summary + '\n' + params.text );
			return jq( { result: 'Success' } );
		};
		Api.prototype.post = function ( p ) {
			log.push( { post: p } );
			if ( p.action === 'purge' ) {
				p.titles.split( '|' ).forEach( function ( t ) { if ( pages[ t ] ) { parse( t ); } } );
				say( '── PURGE (links update) ' + p.titles.split( '|' ).join( ', ' ) );
			}
			return jq( {} );
		};

		function Title( t ) { this.t = wt.normTitle( t ); }
		Title.newFromText = function ( t ) {
			return /[#<>[\]|{}]/.test( t ) || !String( t ).trim() ? null : new Title( t );
		};
		Title.prototype.getNamespaceId = function () { return nsOf( this.t ); };
		Title.prototype.getPrefixedText = function () { return this.t; };
		Title.prototype.getTalkPage = function () { return new Title( 'Talk:' + this.t ); };

		const mw = {
			Api: Api,
			Title: Title,
			config: { get: function () { return null; } },
			util: { getUrl: function ( t, q ) {
				return 'https://coasterpedia.net/wiki/' + encodeURIComponent( t.replace( / /g, '_' ) ) +
					( q ? '?' + Object.keys( q ).map( function ( k ) { return k + '=' + q[ k ]; } ).join( '&' ) : '' );
			} },
			user: { getRights: function () {
				return Promise.resolve( [ 'edit', 'move' ].concat( opts.suppress === false ? [] : [ 'suppressredirect' ] ) );
			} }
		};

		return { mw: mw, pages: pages, log: log, backlinks: backlinks, SIBLINGS: SIBLINGS };
	}

	if ( typeof module !== 'undefined' && module.exports ) {
		module.exports = makeFakeWiki;
	} else {
		root.makeFakeWiki = makeFakeWiki;
	}
}( this ) );
