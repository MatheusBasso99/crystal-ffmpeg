require "xml"

# Element-creation functions from libxml2 that the Crystal standard library
# links against but does not bind (the stdlib `XML` module is read-mostly).
# `FFMPEG::DASH` needs them to insert `<BaseURL>` elements into a parsed
# manifest, mirroring the Ruby gem's Nokogiri-based mutation.
lib LibXML
  fun xmlNewDocRawNode(doc : Doc*, ns : NS*, name : UInt8*, content : UInt8*) : Node*
  fun xmlAddChild(parent : Node*, cur : Node*) : Node*
  fun xmlAddPrevSibling(cur : Node*, elem : Node*) : Node*
end

module FFMPEG
  module DASH
    # :nodoc:
    #
    # Internal helpers for the small amount of DOM mutation the DASH
    # subsystem performs on parsed manifests.
    module XMLSupport
      # Creates a `<name>content</name>` element in *parent*'s namespace and
      # document and appends it as *parent*'s last child.
      def self.append_element(parent : XML::Node, name : String, content : String) : Nil
        LibXML.xmlAddChild(parent.to_unsafe, create_element(parent, name, content))
      end

      # Creates a `<name>content</name>` element in *parent*'s namespace and
      # document and inserts it immediately before *sibling*.
      def self.prepend_element_before(
        parent : XML::Node,
        sibling : XML::Node,
        name : String,
        content : String,
      ) : Nil
        LibXML.xmlAddPrevSibling(sibling.to_unsafe, create_element(parent, name, content))
      end

      private def self.create_element(parent : XML::Node, name : String, content : String) : LibXML::Node*
        pointer = parent.to_unsafe
        LibXML.xmlNewDocRawNode(pointer.value.doc, pointer.value.ns, name.to_unsafe, content.to_unsafe)
      end
    end
  end
end
