<template>
	<section class="pt-run" :aria-busy="loading ? 'true' : 'false'">
		<header class="pt-run__head">
			<h2 class="pt-run__title"><a :href="url( item.title, item.redirectTo ? { redirect: 'no' } : undefined )" target="_blank" rel="noopener">{{ item.title }}</a></h2>
			<p class="pt-run__meta">{{ headline }}</p>
		</header>

		<div class="pt-notes">
			<div class="pt-note">
				<strong>Why</strong>
				<span v-if="item.reason">
					<template v-for="( b, i ) in bits( item.reason )" :key="i"><a v-if="b.href" :href="b.href" target="_blank" rel="noopener noreferrer nofollow">{{ b.text }}</a><template v-else>{{ b.text }}</template></template>
				</span>
				<span v-else>No reason given.</span>
				<span v-if="item.fromAfd" class="pt-hint">The notice gives no reason. This is from Articles for deletion.</span>
				<span v-if="item.afd" class="pt-hint">On Articles for deletion: {{ plain( item.afd ) }}</span>
			</div>
			<div v-for="( c, n ) in comments" :key="c.time + n" class="pt-note">
				<span class="pt-hint"><strong>{{ c.user || 'Unsigned' }}</strong> · {{ date( c.time ) }}</span>
				<p v-for="( para, j ) in c.text.split( '\n' )" :key="j" class="pt-work__said">
					<template v-for="( b, i ) in bits( para )" :key="i"><a v-if="b.href" :href="b.href" target="_blank" rel="noopener noreferrer nofollow">{{ b.text }}</a><template v-else>{{ b.text }}</template></template>
				</p>
			</div>
		</div>

		<cdx-message v-if="loadError" type="error">{{ loadError }}</cdx-message>

		<!-- What's at stake, beside the page that would stay when there's one. -->
		<table class="pt-versus">
			<thead>
				<tr>
					<td></td>
					<th scope="col">{{ other ? 'Nominated' : 'This page' }}</th>
					<th v-if="other" scope="col">Would stay: <a :href="url( other.title )" target="_blank" rel="noopener">{{ other.title }}</a></th>
				</tr>
			</thead>
			<tbody>
				<tr v-if="lead || ( other && other.lead )">
					<th scope="row">How it starts</th>
					<td>{{ lead || 'No opening text' }}</td>
					<td v-if="other">{{ other.lead || ( other.html ? 'No opening text' : '…' ) }}</td>
				</tr>
				<tr>
					<th scope="row">Articles linking here</th>
					<td><a :href="url( 'Special:WhatLinksHere/' + item.title )" target="_blank" rel="noopener">{{ counted( deps ) }}</a></td>
					<td v-if="other"><a :href="url( 'Special:WhatLinksHere/' + other.title )" target="_blank" rel="noopener">{{ counted( other.deps ) }}</a></td>
				</tr>
				<tr v-if="item.ns === 14"><th scope="row">Pages in it</th><td>{{ deps ? deps.members : '…' }}</td></tr>
				<tr v-if="item.ns === 6"><th scope="row">Pages using it</th><td>{{ deps ? deps.used : '…' }}</td></tr>
			</tbody>
		</table>
		<p v-if="item.ns === 0" class="pt-hint">The count includes links from the navigation boxes at the foot of articles.</p>

		<div v-if="other && other.html" class="t-segmented pt-view" role="group" aria-label="Show">
			<button type="button" class="t-segmented__option" :aria-pressed="view === 'this' ? 'true' : 'false'" @click="view = 'this'">{{ item.title }}</button>
			<button type="button" class="t-segmented__option" :aria-pressed="view === 'other' ? 'true' : 'false'" @click="view = 'other'">{{ other.title }}</button>
		</div>
		<div class="pt-preview__body" @click="onPreviewClick">
			<p v-if="!shownHtml" class="pt-hint">{{ loading ? 'Rendering the page…' : 'Nothing to show.' }}</p>
			<div v-else v-html="shownHtml"></div>
		</div>

		<!-- ── The decision ───────────────────────────────────────────── -->
		<fieldset class="pt-fieldset">
			<legend class="pt-legend">What should happen to it?</legend>
			<div class="pt-picklist">
				<label v-for="c in choices" :key="c.key" class="pt-picklist__row" :class="{ 'pt-picklist__row--on': pick === c.key }">
					<input v-model="pick" type="radio" name="pt-del-pick" :value="c.key">
					<span class="pt-choice"><span>{{ c.label }}</span><span class="pt-hint">{{ c.hint }}</span></span>
				</label>
			</div>
		</fieldset>
		<p v-if="!canDelete" class="pt-hint">Only an admin can delete a page.</p>

		<div v-if="pick" class="pt-panel">
			<template v-if="pick === 'redirect'">
				<cdx-field class="pt-field">
					<template #label>Redirect it to</template>
					<cdx-lookup
						v-model:selected="targetPicked"
						v-model:input-value="target"
						:menu-items="targetItems"
						placeholder="The page that stays"
						@input="onTargetInput"
						@update:selected="onTargetPick"
						@blur="onTargetBlur"
					>
						<template #no-results>No article starts with that.</template>
					</cdx-lookup>
					<template v-if="targetError" #help-text>{{ targetError }}</template>
				</cdx-field>
				<div v-if="copyable.length" class="pt-compare">
					<p class="pt-legend">Only on the nominated page</p>
					<ul class="pt-list">
						<li v-for="row in copyable" :key="row.key" class="pt-compare__row">
							<span class="pt-compare__key">{{ fieldWords( row.key ) }}</span>
							<span>{{ plain( row.value ) }}</span>
							<cdx-button v-if="copied.indexOf( row.key ) === -1" :disabled="busy" @click="copy( row )">Copy across</cdx-button>
							<span v-else class="pt-done">Copied</span>
						</li>
					</ul>
				</div>
				<p v-if="redirects.length" class="pt-hint">{{ redirectsLine }}</p>
			</template>

			<template v-else-if="pick === 'remove'">
				<cdx-message v-if="risk" type="warning">{{ risk }}</cdx-message>
				<cdx-field class="pt-field">
					<template #label>Reason</template>
					<template #help-text>Goes in the deletion log, where anyone can read it.</template>
					<cdx-text-input v-model="why"></cdx-text-input>
				</cdx-field>
				<cdx-checkbox v-if="redirects.length" v-model="withRedirects">{{ redirectsLine }}</cdx-checkbox>
			</template>

			<cdx-field v-else-if="pick === 'keep'" class="pt-field">
				<template #label>Why it should stay</template>
				<template #help-text>Goes in the page history{{ nominatorCanHear ? ' and the message' : '' }}.</template>
				<cdx-text-input v-model="keepWhy" placeholder="It's a different ride from the one at the same park"></cdx-text-input>
			</cdx-field>

			<cdx-field v-else class="pt-field">
				<template #label>{{ item.discussion ? 'Your reply' : 'What to ask' }}</template>
				<template #help-text>{{ askHelp }}</template>
				<cdx-text-area v-model="ask" :rows="4"></cdx-text-area>
			</cdx-field>

			<template v-if="pick !== 'ask' && nominatorCanHear">
				<cdx-checkbox v-model="send">Tell {{ item.nominator }} what you decided</cdx-checkbox>
				<cdx-text-area v-if="send" :model-value="message" :rows="3" :aria-label="'Message to ' + item.nominator" @update:model-value="onType"></cdx-text-area>
			</template>
		</div>

		<cdx-message v-if="error" type="error">{{ error }}</cdx-message>

		<div class="pt-actions">
			<cdx-button action="progressive" weight="primary" :disabled="busy || !canSubmit" @click="submit">{{ submitLabel }}</cdx-button>
			<cdx-button weight="quiet" :disabled="busy" @click="openEditor">Edit page ↗</cdx-button>
			<span class="pt-actions__spacer"></span>
			<cdx-button weight="quiet" :disabled="busy" @click="$emit( 'skip' )">Skip <kbd>J</kbd></cdx-button>
		</div>
	</section>
</template>

<script>
// One nomination: why, what depends on the page, the page itself beside the one
// that would stay, and the four things a patroller can do about it. Nothing is
// chosen to begin with, so no single click can delete or redirect a page.
const { defineComponent } = require( 'vue' );
const { CdxButton, CdxMessage, CdxField, CdxTextArea, CdxTextInput, CdxCheckbox, CdxLookup } = require( '@wikimedia/codex' );
const api = require( './patrol-api.js' );
const core = require( './patrol-core.js' );

// An IP address or a temporary account: nobody reads the talk page later.
const NO_ACCOUNT = /^(?:\d+\.\d+\.\d+\.\d+|[0-9a-f]*:[0-9a-f:]+|~\d{4}.*)$/i;

// The first real sentence or two of a rendered page, past the infobox and notices.
function leadOf( html ) {
	const doc = new DOMParser().parseFromString( html, 'text/html' );
	const p = Array.prototype.filter.call( doc.querySelectorAll( 'p' ), function ( el ) {
		return !el.closest( 'table, aside, figure, .t-mbox, .mbox, .infobox, .mw-references-wrap' ) && el.textContent.trim().length > 30;
	} )[ 0 ];
	if ( !p ) {
		return '';
	}
	Array.prototype.forEach.call( p.querySelectorAll( 'sup, style' ), function ( el ) { el.remove(); } );
	const text = p.textContent.replace( /\s+/g, ' ' ).trim();
	return text.length > 320 ? text.slice( 0, 320 ).replace( /\s+\S*$/, '' ) + '…' : text;
}

module.exports = exports = defineComponent( {
	name: 'PatrolDeletionItem',
	components: { CdxButton, CdxMessage, CdxField, CdxTextArea, CdxTextInput, CdxCheckbox, CdxLookup },
	props: {
		// From api.fetchNominations().
		item: { type: Object, required: true },
		rights: { type: Array, default: function () { return []; } }
	},
	emits: [ 'done', 'asked', 'skip' ],
	data: function () {
		return {
			loading: true, loadError: '', html: '', lead: '', deps: null, creator: '',
			view: 'this', other: null, otherSeq: 0,
			pick: '', target: '', targetPicked: null, targetItems: [], targetError: '', lookupSeq: 0, copied: [],
			why: core.plainText( this.item.reason ), keepWhy: '', ask: '', withRedirects: true,
			send: true, typed: null,
			busy: false, error: ''
		};
	},
	computed: {
		canDelete: function () { return this.rights.indexOf( 'delete' ) !== -1; },
		comments: function () { return this.item.discussion ? this.item.discussion.comments : []; },
		headline: function () {
			const it = this.item;
			return ( it.nominator ? 'Nominated by ' + it.nominator : 'Nominated' ) + ' on ' + core.longDate( it.nominated ) + '.' +
				( it.redirectTo ? ' It\'s already a redirect to ' + it.redirectTo + '.' : '' );
		},
		redirects: function () { return this.deps ? this.deps.redirects : []; },
		redirectsLine: function () {
			const r = this.redirects;
			const names = r.length > 3 ? r.slice( 0, 3 ).join( ', ' ) + ' and ' + ( r.length - 3 ) + ' more' : r.join( ', ' );
			const many = r.length === 1 ? 'redirect' : r.length + ' redirects';
			return this.pick === 'remove' ? 'Delete the ' + many + ' to it as well: ' + names :
				'The ' + many + ' to this page will go to the new one too: ' + names + '.';
		},
		// A file or category can't usefully redirect, and a redirect already does.
		choices: function () {
			const it = this.item;
			const out = [];
			if ( it.ns !== 6 && it.ns !== 14 && !it.redirectTo ) {
				out.push( { key: 'redirect', label: this.other ? 'Redirect it to ' + this.other.title : 'Redirect it to another page', hint: 'Its text stays in the history, and links to it still work.' } );
			}
			if ( this.canDelete ) {
				out.push( { key: 'remove', label: 'Delete it', hint: 'Links from other pages will stop working.' } );
			}
			out.push( { key: 'keep', label: it.redirectTo ? 'Keep the redirect' : 'Keep it', hint: 'Takes the deletion notice off the page.' } );
			if ( it.talk ) {
				out.push( it.discussion ?
					{ key: 'ask', label: 'Carry on the discussion', hint: 'Adds your reply to the talk page.' } :
					{ key: 'ask', label: 'Ask other editors first', hint: 'Starts a discussion on the talk page. The page stays nominated.' } );
			}
			return out;
		},
		risk: function () {
			const d = this.deps;
			if ( !d ) {
				return '';
			}
			const s = function ( n, one, many ) { return n === 1 ? '1 ' + one : n.toLocaleString( 'en-GB' ) + ( d.more && many === 'articles link here.' ? ' or more ' : ' ' ) + many; };
			if ( this.item.ns === 14 && d.members ) {
				return s( d.members, 'page is still in this category.', 'pages are still in this category.' );
			}
			if ( this.item.ns === 6 && d.used ) {
				return s( d.used, 'page still uses this file.', 'pages still use this file.' );
			}
			return d.links ? s( d.links, 'article links here.', 'articles link here.' ) + ' Redirecting the page would keep ' + ( d.links === 1 ? 'that link' : 'those links' ) + ' working.' : '';
		},
		shownHtml: function () { return this.view === 'other' && this.other ? this.other.html : this.html; },
		// Infobox fields the nominated page fills in and the one that stays leaves blank.
		copyable: function () {
			return !this.other ? [] : core.compareInfoboxes( core.readInfobox( this.item.text ), core.readInfobox( this.other.text ) )
				.filter( function ( r ) { return r.status === 'only'; } );
		},
		nominatorCanHear: function () {
			const u = this.item.nominator;
			return !!u && u !== api.me() && !NO_ACCOUNT.test( u );
		},
		pageLink: function () { return '[[' + ( this.item.ns === 6 || this.item.ns === 14 ? ':' : '' ) + this.item.title + ']]'; },
		draft: function () {
			const thanks = 'Thanks for nominating ';
			switch ( this.pick ) {
				case 'redirect':
					return thanks + this.pageLink + '. I\'ve redirected it to ' + ( this.other ? '[[' + this.other.title + ']]' : 'the page that stays' ) + ', and its text is still in the page history.';
				case 'remove':
					return thanks + '“' + this.item.title + '” for deletion. I\'ve deleted it.';
				default:
					return thanks + this.pageLink + ' for deletion. I\'ve kept it: ' + ( this.keepWhy.trim() || '…' );
			}
		},
		// The draft follows the choices until the patroller types over it.
		message: function () { return this.typed === null ? this.draft : this.typed; },
		// Who a new discussion tells: whoever nominated the page and whoever made it.
		mentions: function () {
			return this.item.discussion ? [] : [ this.item.nominator, this.creator ].filter( function ( u, i, all ) {
				return u && u !== api.me() && !NO_ACCOUNT.test( u ) && !/bot$/i.test( u ) && all.indexOf( u ) === i;
			} );
		},
		askHelp: function () {
			const who = this.mentions.join( ' and ' );
			return 'Posted on ' + this.item.talk + ', signed with your name.' + ( who ? ' It starts with a mention of ' + who + ', which notifies them.' : '' ) +
				' The page waits under Being discussed until someone replies, or for two weeks.';
		},
		canSubmit: function () {
			switch ( this.pick ) {
				case 'redirect': return !!this.other && !this.targetError && this.target.trim() === this.other.title;
				case 'remove': return !!this.why.trim();
				case 'keep': return !!this.keepWhy.trim();
				case 'ask': return !!this.ask.trim();
				default: return false;
			}
		},
		submitLabel: function () {
			if ( this.busy ) {
				return 'Saving…';
			}
			return {
				redirect: 'Redirect the page', remove: 'Delete the page', keep: 'Keep the page',
				ask: this.item.discussion ? 'Reply' : 'Start the discussion'
			}[ this.pick ] || 'Choose what should happen';
		}
	},
	watch: {
		// Each choice has its own wording, so a message typed for one doesn't follow to the next.
		pick: function ( v ) {
			this.typed = null;
			this.error = '';
			if ( v === 'ask' && !this.ask && !this.item.discussion ) {
				this.ask = this.question();
			}
		}
	},
	mounted: function () {
		const self = this;
		const it = this.item;
		Promise.all( [
			api.previewHtml( it.revid ).then( function ( html ) {
				self.html = html;
				self.lead = it.redirectTo ? '' : leadOf( html );
			} ),
			api.dependents( it.title, it.ns ).then( function ( d ) { self.deps = d; } ),
			api.createdBy( it.title ).then( function ( u ) { self.creator = u; } )
		] ).catch( function ( e ) {
			self.loadError = 'Couldn\'t load the page: ' + e.message;
		} ).then( function () { self.loading = false; } );
		// The reason usually links to the page that should stay.
		if ( it.ns !== 6 && it.ns !== 14 && !it.redirectTo ) {
			const first = core.linkedArticles( it.reason + ' ' + it.afd, it.title )[ 0 ];
			if ( first ) {
				this.target = first;
				this.loadTarget();
			}
		}
	},
	beforeUnmount: function () {
		clearTimeout( this.lookupTimer );
	},
	methods: {
		url: function ( t, params ) { return mw.util.getUrl( t, params ); },
		date: core.longDate,
		plain: core.plainText,
		fieldWords: core.fieldWords,
		bits: function ( v ) {
			return core.textBits( v ).map( function ( b ) {
				return { text: b.text, href: b.url || ( b.page ? mw.util.getUrl( b.page ) : '' ) };
			} );
		},
		counted: function ( d ) { return d ? d.links.toLocaleString( 'en-GB' ) + ( d.more ? ' or more' : '' ) : '…'; },
		question: function () {
			const it = this.item;
			return 'Should this page be ' + ( this.other ? 'redirected to [[' + this.other.title + ']]' : 'deleted' ) + '? ' +
				( it.nominator && it.nominator !== api.me() ? it.nominator + ' nominated it' : 'It was nominated' ) + ' on ' + core.longDate( it.nominated ) +
				( it.reason ? ', saying: “' + core.plainText( it.reason ).replace( /~{3,}/g, '' ) + '”' : ', without giving a reason.' );
		},
		onType: function ( v ) { this.typed = v; },
		loadTarget: function () {
			const self = this;
			const title = this.target.trim();
			const seq = ++this.otherSeq;
			this.targetError = '';
			if ( !title ) {
				this.other = null;
				this.view = 'this';
				return;
			}
			api.redirectTarget( title ).then( function ( p ) {
				if ( seq !== self.otherSeq ) {
					return;
				}
				if ( !p || p.title === self.item.title ) {
					self.other = null;
					self.view = 'this';
					self.targetError = p ? 'That leads back to this page.' : 'There\'s no page called “' + title + '”.';
					return;
				}
				self.target = p.title;
				self.copied = [];
				self.other = { title: p.title, text: p.text, html: '', lead: '', deps: null };
				api.previewHtml( p.revid ).then( function ( html ) {
					if ( seq === self.otherSeq ) {
						self.other.html = html;
						self.other.lead = leadOf( html );
					}
				}, function () {} );
				api.dependents( p.title, p.ns ).then( function ( d ) {
					if ( seq === self.otherSeq ) {
						self.other.deps = d;
					}
				}, function () {} );
			}, function ( e ) {
				if ( seq === self.otherSeq ) {
					self.targetError = 'Couldn\'t read “' + title + '”: ' + e.message;
				}
			} );
		},
		onTargetInput: function ( v ) {
			const self = this;
			const q = ( v || '' ).trim();
			const own = this.item.title;
			clearTimeout( this.lookupTimer );
			const seq = ++this.lookupSeq;
			if ( !q ) {
				this.targetItems = [];
				return;
			}
			this.lookupTimer = setTimeout( function () {
				api.searchPages( q ).catch( function () { return []; } ).then( function ( titles ) {
					if ( seq === self.lookupSeq ) {
						self.targetItems = titles.filter( function ( t ) { return t !== own; } ).map( function ( t ) { return { value: t, label: t }; } );
					}
				} );
			}, 250 );
		},
		onTargetPick: function ( v ) {
			if ( v ) {
				this.target = v;
				this.loadTarget();
			}
		},
		// A title typed in full and never picked still counts.
		onTargetBlur: function () {
			if ( this.target.trim() !== ( this.other ? this.other.title : '' ) ) {
				this.loadTarget();
			}
		},
		copy: function ( row ) {
			const self = this;
			this.busy = true;
			this.error = '';
			api.copyField( this.other.title, row.key, row.value, this.item.title ).then( function () {
				self.copied.push( row.key );
			}, function ( e ) {
				self.error = e.message;
			} ).then( function () { self.busy = false; } );
		},
		// Links in a rendered page open in a new tab, so the list isn't lost.
		onPreviewClick: function ( e ) {
			const a = e.target && e.target.closest ? e.target.closest( 'a' ) : null;
			const href = a ? a.getAttribute( 'href' ) || '' : '';
			if ( !href || href.charAt( 0 ) === '#' ) {
				return;
			}
			e.preventDefault();
			window.open( a.href, '_blank', 'noopener' );
		},
		openEditor: function () {
			window.open( mw.util.getUrl( this.item.title, { action: 'edit' } ), '_blank', 'noopener' );
		},
		submit: function () {
			const self = this;
			const it = this.item;
			const pick = this.pick;
			const other = this.other;
			if ( !this.canSubmit || this.busy ) {
				return;
			}
			this.busy = true;
			this.error = '';
			if ( pick === 'ask' ) {
				const text = this.mentions.map( function ( u ) { return '@[[User:' + u + '|' + u + ']] '; } ).join( '' ) + this.ask.trim();
				api.discussNomination( it, text ).then( function () {
					self.$emit( 'asked', it.key, { user: api.me(), time: new Date().toISOString(), text: text }, 'Asked other editors about ' + it.title );
				}, function ( e ) { self.error = e.message; } ).then( function () { self.busy = false; } );
				return;
			}
			const message = this.nominatorCanHear && this.send ? this.message.trim() : '';
			( pick === 'redirect' ? api.redirectNominated( it, other.title, this.redirects ) :
				pick === 'remove' ? api.deleteNominated( it, this.why.trim(), this.withRedirects ? this.redirects : [] ) :
				api.keepNominated( it, this.keepWhy.trim() )
			).then( function ( missed ) {
				let words = pick === 'redirect' ? 'Redirected ' + it.title + ' to ' + other.title : ( pick === 'remove' ? 'Deleted ' : 'Kept ' ) + it.title;
				if ( Array.isArray( missed ) && missed.length ) {
					words += '. Couldn\'t change ' + ( missed.length === 1 ? 'the redirect ' : 'these redirects: ' ) + missed.join( ', ' );
				}
				// The decision is made whether or not the message goes.
				return !message ? words : api.sendMessage( it.nominator, {
					text: message, labels: [ 'Deletion nomination' ], page: it.title, heading: 'Your nomination of ' + it.title, join: false
				} ).then( function () { return words + ' and told ' + it.nominator; }, function ( e ) {
					return words + '. The message to ' + it.nominator + ' didn\'t send: ' + e.message;
				} );
			} ).then( function ( words ) {
				self.$emit( 'done', it.key, words );
			}, function ( e ) { self.error = e.message; } ).then( function () { self.busy = false; } );
		}
	}
} );
</script>
