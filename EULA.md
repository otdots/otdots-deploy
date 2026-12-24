# OtDots End User Licence Agreement

Version: 1.0, dated \[date\].

## 1. Parties, acceptance and definitions

1.1 This End User Licence Agreement (“Agreement”) is between **OTdots B.V.**, a private limited company registered in the Netherlands under Chamber of Commerce (KvK) number 42003141, with its registered office at Kastanjelaan 400, 5616 LZ Eindhoven, the Netherlands, VAT number NL869236143B01 (“OTdots”, “we”), and the organisation that installs, accesses or uses the Software (“Customer”, “you”).

1.2 You accept this Agreement when an authorised person ticks “I accept” in the Software, answers yes when the installer asks or passes its acceptance option, or signs an order that refers to it. The person who accepts confirms that they may bind the Customer. If you do not accept, do not install or use the Software.

1.3 If you have a signed agreement with OTdots that covers the Software, that agreement takes precedence where it differs from this one.

1.4 Definitions:

- **Software**: the OtDots platform (core, edge runtime, web console, installer, connectors and apps supplied by OTdots), in object code, with its documentation, updates and container images.
- **Licence Key**: the electronically signed file issued by OTdots that names the Customer, the installation (Install ID), the licence type, the period, the number of edges, and the modules and connectors that are enabled.
- **Installation**: one deployment of the Software’s core, identified by its Install ID, with the edges connected to it.
- **Edge**: an edge runtime connected to an Installation, which acquires and processes data.
- **Customer Data**: all data the Customer or its users put into, collect with or create with the Software.
- **Authorised Users**: the Customer’s employees and contractors who use the Software for the Customer.

## 2. Licence grant and restrictions

2.1 Subject to this Agreement and payment of any fees due, OTdots grants the Customer a non-exclusive, non-transferable, non-sublicensable licence, for the period and within the limits of its Licence Key, to install and use the Software for the Customer’s own internal business purposes.

2.2 The limits are those in the Licence Key: the Installation it is bound to, the number of Edges, the number of organisations, apps and users where stated, the enabled modules and connectors, and the period. Use beyond them needs a new Licence Key.

2.3 The Customer may make copies needed for installation, backup and disaster recovery, and keep the copyright notices on them.

2.4 The Customer shall not, and shall not allow anyone to:

1. circumvent, disable or tamper with the Licence Key check, its clock checks, the device binding or any other technical limit of the Software;
2. copy, modify, translate or create derivative works of the Software, except as allowed above or by law;
3. decompile, disassemble or reverse engineer the Software, except as mandatory law allows (Article 45m of the Dutch Copyright Act and the EU Software Directive 2009/24/EC, for interoperability) and only after asking OTdots for the information first;
4. sell, rent, lend, sublicense or otherwise make the Software available to third parties, or run it as a hosted service for third parties, unless OTdots allows this in writing;
5. remove or change notices of ownership, licence or origin;
6. use the Software to break the law or the rights of others.

2.5 The Software is licensed, not sold. OTdots and its licensors keep all intellectual property rights in the Software. Apps, scripts and configurations that the Customer creates itself with the Software belong to the Customer.

## 3. Licence types

The licence type and its limits are stated in the Licence Key. An Installation that has never had a Licence Key runs on Community (3.2).

3.1 **End of a licence.** Before a Licence Key’s end date the Software shows a warning. After it, the Software locks: sign-in and the licence screen stay available and other functions stop until a new Licence Key is loaded. No licence type deletes Customer Data.

3.2 **Community** is the built-in licence of an Installation that has never had a Licence Key. It is free, has no end date and allows 1 organisation, 1 app, 1 user and 1 edge, with the default connectors. Once a Licence Key has been loaded, Community does not apply again to that Installation.

## 4. Licence Keys, enforcement, Customer Data and privacy

4.1 **Licence Keys.** The Software checks its Licence Key. A Licence Key that is missing, invalid, issued for another Installation or device, not yet valid or expired locks the Software as in 3.1. Locking never prevents the Software from starting. If the Installation exceeds its edge limit, the Software stops edges until it is back within the limit; stopped edges keep their data.

4.2 **Moving an Installation.** A Licence Key is bound to one Installation and, where it says so, to one device. To move to new hardware, the Customer asks OTdots for a new binding; OTdots will not unreasonably refuse.

4.3 **Customer Data stays with the Customer.** The Software runs on infrastructure the Customer controls. Customer Data is stored there and is not sent to OTdots. The Customer is responsible for its own backups, using the Software’s backup function or its own means.

4.4 **What OTdots receives.** The Software does not send usage statistics or Customer Data to OTdots. OTdots only receives what the Customer sends itself: to get a Licence Key, an activation request (Install ID, device key, customer name and contact details), and information shared for support.

4.5 **Personal data.** For Customer Data that contains personal data, the Customer is the controller and is responsible for complying with the data protection law that applies to it, such as the EU General Data Protection Regulation (GDPR), the UK GDPR or the laws of US states. OTdots does not process that data when the Customer runs the Software itself. If OTdots gets access to it, for example in support or in a hosted service, the parties will first sign a data processing agreement under Article 28 GDPR. Using Community, and accepting this Agreement, gives OTdots no personal data: the acceptance is recorded only in the Customer’s own Installation. OTdots itself processes only the name, email address, company and Install ID of the Customer’s representatives who request or activate a Licence Key, or contact OTdots. It uses them to issue and manage licences, answer questions, send notices and invoices, and keep the records the law requires, on the basis of this Agreement and OTdots’ legitimate interest. It keeps them for as long as the licence relationship lasts and then for as long as Dutch tax law requires (7 years), shares them only with service providers that work for OTdots (such as email and accounting), and does not sell them. A representative may ask OTdots to see, correct or delete their data, or object to its use, by email to service@otdots.com, and may complain to the Dutch Data Protection Authority (Autoriteit Persoonsgegevens).

4.6 **Third-party sources.** When the Customer connects the Software to its own systems, external databases, feeds or registries, the Customer is responsible for having the right to do so and for complying with those sources’ terms.

4.7 **Installation and updates at the Customer’s risk.** The Customer chooses the systems on which it installs the Software and decides when to install, update or remove it. Before doing so, the Customer checks the system requirements in the documentation, makes a backup of its data and systems, and, for production systems, tests on a non-production system first. OTdots is not liable for damage to the Customer’s other software, systems or data caused by installing, updating or removing the Software, except as stated in 6.3.

## 5. Third-party software, updates and support

5.1 **Open-source components.** The Software includes open-source components, listed with their licences in the THIRD\_PARTY\_NOTICES file shipped with the Software. Those components are licensed under their own licences, which take precedence over this Agreement for those components. Nothing in this Agreement limits rights those licences give.

5.2 **Apps and connectors from others.** Apps and connector types the Customer imports from sources other than OTdots, including open-source projects such as CRACY, are not part of the Software. They are governed by their own licences, and the Customer imports them at its own risk.

5.3 **Updates.** OTdots may provide updates. Updates are covered by this Agreement unless they come with other terms. The Customer decides when to apply them. OTdots supports the current and the previous major version.

5.4 **Support.** This Agreement includes no support. Support, if any, is agreed separately in writing.

5.5 **Security.** OTdots will make reasonable efforts to fix security vulnerabilities it learns of in supported versions and to inform customers about them, in line with its obligations under the EU Cyber Resilience Act (Regulation (EU) 2024/2847) where they apply. Security reports can be sent to security@otdots.com.

## 6. No warranty, liability, termination and export

6.1 **No warranty.** The Software is provided “as is” and “as available”. To the extent the law allows, OTdots gives no warranties, express or implied, including that the Software is free of errors, runs without interruption or is fit for a particular purpose.

6.2 **Limitation of liability.** OTdots’ total liability under or in connection with this Agreement is limited to EUR 100 or, if higher, the amount the Customer paid OTdots for the Software in the 12 months before the event. OTdots is not liable for indirect or consequential loss, including lost profit, lost savings, business interruption, or loss or corruption of data. A claim lapses unless the Customer reports it to OTdots in writing within 12 months after it became aware of the damage.

6.3 **Exceptions.** The limits in 6.2 do not apply to damage caused by OTdots’ intent or deliberate recklessness (*opzet of bewuste roekeloosheid*), or where mandatory law, including the mandatory law of the Customer’s own country, does not allow a limit.

6.4 **Termination.** This Agreement ends when the licence period ends. OTdots may end it in writing if the Customer breaches it and does not cure the breach within 30 days of notice. The Customer may end it at any time by stopping all use and removing the Software. On termination, the Customer stops using the Software, except to export Customer Data within 30 days. Sections 2.5, 4, 6 and 7 survive termination.

6.5 **Export control and sanctions.** The Customer complies with the export control and sanctions laws that apply to it, including those of the EU, the Netherlands and, where they apply to the Customer, the United States and its own country, and does not use or make the Software available in breach of them.

## 7. Governing law and general terms

7.1 **Governing law.** This Agreement is governed by the laws of the Netherlands. The UN Convention on Contracts for the International Sale of Goods (CISG) does not apply.

7.2 **Courts.** If the Customer is established in the European Union, disputes go to the District Court of Oost-Brabant (Rechtbank Oost-Brabant), the Netherlands. If the Customer is established outside the European Union, disputes are settled by arbitration under the Arbitration Rules of the Netherlands Arbitration Institute (NAI), by one arbitrator, seated in Amsterdam, in English. Either party may ask a competent court for urgent interim measures. This does not take away a right that mandatory law gives a party to go to another court.

7.3 **Business use.** The Software is meant for business use. If a consumer uses it, the consumer keeps the rights that mandatory consumer law of their own country gives them. The same applies to any other mandatory law of the Customer’s country that cannot be excluded by agreement.

7.4 **General terms.** No general terms and conditions of the Customer apply.

7.5 **Changes.** OTdots may publish new versions of this Agreement. A new version applies to an Installation from the moment it is accepted in the Software, or when a new Licence Key is loaded. The current version stays in force until then.

7.6 **Other terms.** If a provision is invalid, the rest stays in force, and the parties replace it with a valid provision that comes closest to its purpose. The Customer may not assign this Agreement without OTdots’ written consent; OTdots may assign it to a successor of its business. Notices are given in writing, by email to service@otdots.com. This Agreement is written in English; a translation is for convenience only.

**Contact:** OTdots B.V., Kastanjelaan 400, 5616 LZ Eindhoven, the Netherlands, KvK 42003141, VAT NL869236143B01, service@otdots.com.
