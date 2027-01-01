/*
 * A fake wiki for the ResortBox dialog, shared by dialog_tests.js (node) and
 * preview.html (browser). Holds a few real wrappers and park pages as they
 * stood on 2026-11-23, and answers the API calls the dialog makes:
 * embeddedin, revisions, templates, existence, park search, edit, purge.
 *
 * Transclusion is worked out from the wikitext the way the wiki records it:
 * a page transcludes every template it calls, and through a wrapper, the side
 * box too.
 */
( function ( root ) {
	'use strict';

	function makeFakeWiki( wt, opts ) {
		opts = opts || {};
		const log = [];
		const say = opts.say || function () {};
		let nextId = 95000;
		const pages = {}; // title → { id, ns, text }

		function nsOf( title ) {
			return /^Template:/.test( title ) ? 10 : 0;
		}
		function put( title, text ) {
			if ( pages[ title ] ) { pages[ title ].text = text; } else {
				pages[ title ] = { id: nextId++, ns: nsOf( title ), text: text };
			}
		}
		function redirectOf( title ) {
			const m = /^#REDIRECT\s*\[\[([^\]]+)\]\]/i.exec( ( pages[ title ] || {} ).text || '' );
			return m ? wt.normTitle( m[ 1 ] ) : null;
		}

		const CAT = '<noinclude>[[Category:Resort side notice templates]]</noinclude>';
		put( 'Template:Resort side box', '{{#invoke:Infobox/resort|main}}<noinclude>{{/doc}}[[Category:Side notice templates]]</noinclude>' );
		put( 'Template:Alton Towers Resort', '{{Resort side box|resort_name=Alton Towers Resort\n|parks_list=*[[Alton Towers]]\n*[[Alton Towers Waterpark]]}}' + CAT );
		put( 'Template:Yomiuriland', '{{Resort side box|resort_name=Yomiuriland\n|parks_list=\n* [[Yomiuriland]]\n}}' + CAT );
		put( 'Template:Europa-Park Erlebnis-Resort', '{{Resort side box|resort_name=Europa-Park Erlebnis-Resort\n|parks_list=*[[Europa-Park]]\n*[[Rulantica]]}}' + CAT );

		function park( name, after ) {
			return '{{Infobox amusement park\n|name         = ' + name + '\n|country      = UK\n|status       = operating\n}}\n' +
				( after || '' ) + '\'\'\'' + name + '\'\'\' is a park.\n\n{{Park footer}}';
		}
		put( 'Alton Towers', park( 'Alton Towers', '{{Alton Towers Resort}}\n' ) );
		put( 'Alton Towers Waterpark', park( 'Alton Towers Waterpark', '{{Alton Towers Resort}}\n' ) );
		put( 'Europa-Park', park( 'Europa-Park', '{{Europa-Park Erlebnis-Resort}}\n' ) );
		put( 'Rulantica', park( 'Rulantica', '{{Europa-Park Erlebnis-Resort}}\n' ) );
		put( 'Yomiuriland', park( 'Yomiuriland', '\n' ) );
		put( 'Brean Theme Park', park( 'Brean Theme Park' ) );
		put( 'Brean Splash Waterpark', park( 'Brean Splash Waterpark' ) );
		put( 'Brean Splash', '#REDIRECT [[Brean Splash Waterpark]]' );
		put( 'Alton Towers Hotel', 'A hotel. No infobox.' );
		put( 'Template:Park footer', '' );

		// What a page transcludes, from its wikitext and its templates'.
		function templatesOf( title, seen ) {
			seen = seen || {};
			const out = [];
			const re = /\{\{\s*(?:Template:)?([^{}|#\n]+?)\s*(?:\||\}\})/g;
			let m;
			while ( ( m = re.exec( ( pages[ title ] || {} ).text || '' ) ) ) {
				const t = 'Template:' + wt.normTitle( m[ 1 ] );
				if ( !pages[ t ] || seen[ t ] ) { continue; }
				seen[ t ] = true;
				out.push( t );
				Array.prototype.push.apply( out, templatesOf( t, seen ) );
			}
			return out;
		}

		function byId( id ) {
			return Object.keys( pages ).filter( function ( t ) { return String( pages[ t ].id ) === String( id ); } )[ 0 ];
		}

		function jq( value, code, info ) {
			const delay = opts.delay || 0;
			return { then: function ( ok, fail ) {
				return new Promise( function ( r ) { setTimeout( r, delay ); } ).then( function () {
					return code ? fail( code, { error: { code: code, info: info || code } } ) : ok( value );
				} );
			} };
		}

		function rev( t ) {
			return [ { slots: { main: { content: pages[ t ].text } } } ];
		}

		function Api() {}
		Api.prototype.get = function ( p ) {
			log.push( { get: p } );
			if ( p.list === 'embeddedin' ) {
				return jq( { query: { embeddedin: Object.keys( pages ).filter( function ( t ) {
					return templatesOf( t ).indexOf( p.eititle ) !== -1 && pages[ t ].ns === p.einamespace;
				} ).map( function ( t ) { return { pageid: pages[ t ].id, ns: pages[ t ].ns, title: t }; } ) } } );
			}
			if ( p.action === 'parse' ) {
				const q = ( /\|q=([^}]*)\}\}/.exec( p.text ) || [] )[ 1 ] || '';
				const hits = Object.keys( pages ).filter( function ( t ) {
					return pages[ t ].ns === 0 && /Infobox amusement park/.test( pages[ t ].text ) &&
						t.toLowerCase().indexOf( q.trim().toLowerCase() ) !== -1;
				} ).map( function ( t ) { return { page: t, article: true, country: 'UK' }; } );
				return jq( { parse: { text: '<div class="imagesubjects-data">' + JSON.stringify( { results: hits } ) + '</div>' } } );
			}
			if ( p.pageids ) {
				return jq( { query: { pages: String( p.pageids ).split( '|' ).map( function ( id ) {
					const t = byId( id );
					return { pageid: Number( id ), title: t, revisions: rev( t ) };
				} ) } } );
			}
			const asked = String( p.titles ).split( '|' );
			const redirects = [];
			const titles = asked.map( function ( t ) {
				const to = p.redirects && redirectOf( t );
				if ( to ) { redirects.push( { from: t, to: to } ); return to; }
				return t;
			} );
			return jq( { query: { redirects: redirects, pages: titles.map( function ( t ) {
				if ( !pages[ t ] ) { return { title: t, missing: true }; }
				const out = { pageid: pages[ t ].id, ns: pages[ t ].ns, title: t };
				if ( p.prop === 'revisions' ) { out.revisions = rev( t ); }
				if ( p.prop === 'templates' ) {
					out.templates = templatesOf( t ).map( function ( x ) { return { ns: 10, title: x }; } );
				}
				return out;
			} ) } } );
		};
		Api.prototype.postWithEditToken = function ( p ) {
			log.push( { post: p } );
			if ( p.createonly && pages[ p.title ] ) { return jq( null, 'articleexists' ); }
			put( p.title, p.text );
			say( '── CREATE ' + p.title + '\n   ' + p.summary + '\n' + p.text );
			return jq( { edit: { result: 'Success' } } );
		};
		Api.prototype.edit = function ( title, fn ) {
			const self = this;
			return { then: function ( ok, fail ) {
				return new Promise( function ( r ) { setTimeout( r, opts.delay || 0 ); } ).then( function () {
					if ( !pages[ title ] ) { return fail( 'missingtitle', {} ); }
					const out = fn( { content: pages[ title ].text } );
					if ( out && out.rejected ) { return fail( out.rejected, {} ); }
					log.push( { edit: title, params: out } );
					if ( ( opts.failEdit || [] ).indexOf( title ) !== -1 ) { return fail( 'protectedpage', { error: { info: 'This page is protected.' } } ); }
					const before = pages[ title ].text;
					put( title, out.text );
					say( '── EDIT ' + title + '\n   ' + out.summary + ( before === out.text ? ' (no change)' : '' ) + '\n' + out.text );
					return ok( { edit: { result: 'Success' } } );
				} );
			} };
		};
		Api.prototype.post = function ( p ) {
			log.push( { post: p } );
			if ( p.action === 'purge' ) { say( '── PURGE ' + p.titles ); }
			return jq( {} );
		};

		const mw = {
			Api: Api,
			Title: {
				newFromText: function ( raw ) {
					const s = String( raw || '' ).trim();
					if ( !s || /[[\]{}|#<>]/.test( s ) ) { return null; }
					const m = /^(Template|Category|File)\s*:\s*(.+)$/i.exec( s );
					const ns = m ? { template: 10, category: 14, file: 6 }[ m[ 1 ].toLowerCase() ] : 0;
					const rest = wt.normTitle( m ? m[ 2 ] : s );
					const prefix = m ? m[ 1 ].charAt( 0 ).toUpperCase() + m[ 1 ].slice( 1 ).toLowerCase() + ':' : '';
					return {
						getNamespaceId: function () { return ns; },
						getPrefixedText: function () { return prefix + rest; }
					};
				}
			},
			util: { getUrl: function ( t ) { return '/wiki/' + encodeURIComponent( String( t ).replace( / /g, '_' ) ); } }
		};

		return { mw: mw, pages: pages, log: log, templatesOf: templatesOf };
	}

	// What $.Deferred().reject( code ).promise() looks like to the fake api.edit.
	const jQueryShim = {
		Deferred: function () {
			return { reject: function ( code ) { return { promise: function () { return { rejected: code }; } }; } };
		}
	};

	if ( typeof module !== 'undefined' && module.exports ) {
		module.exports = makeFakeWiki;
		module.exports.jQueryShim = jQueryShim;
	} else {
		root.makeFakeWiki = makeFakeWiki;
		root.jQueryShim = jQueryShim;
	}
}( this ) );
